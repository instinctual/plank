import Foundation

/// One startup attempt may wait longer for a display transition, but repeated
/// progress replies cannot turn it into an unlimited retry loop.
struct PlankSessionStartupDeadline {
    private let maximumDeadline: ContinuousClock.Instant
    private(set) var deadline: ContinuousClock.Instant

    init(now: ContinuousClock.Instant, waitingForRelease: Bool) {
        maximumDeadline = now.advanced(by: .seconds(45))
        deadline = waitingForRelease ? now.advanced(by: .seconds(12)) : maximumDeadline
    }

    mutating func displayTransition() {
        deadline = maximumDeadline
    }

    func canRetry(at now: ContinuousClock.Instant) -> Bool {
        now < deadline
    }

    struct Expired: LocalizedError {
        var errorDescription: String? { "The workstation did not finish starting in time." }
    }

    /// URLSession cancels its underlying request when the losing task is
    /// cancelled. A slow request cannot start a second timeout budget.
    func bounded<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        guard canRetry(at: .now) else { throw Expired() }
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(until: deadline, clock: .continuous)
                throw Expired()
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }

    static func transient(_ error: Error) -> Bool {
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .cannotConnectToHost, .networkConnectionLost, .timedOut: return true
        default: return false
        }
    }

    static func handles(_ status: Int) -> Bool { [401, 409, 425, 503].contains(status) }

    // Only credential-free readiness probes can repeat. The elapsed time
    // spent at the login screen counts against the original startup budget.
    func waitForReplacement(pause: Duration = .milliseconds(350),
                            probe: @escaping @Sendable () async throws -> Bool) async throws {
        while canRetry(at: .now) {
            do {
                if try await bounded(probe) {
                    try Task.checkCancellation()
                    guard canRetry(at: .now) else { break }
                    return
                }
            } catch PlankHTTPError.rejected(503, _) {
                // The new worker can start listening before it is ready.
            } catch where Self.transient(error) {
                // The address may temporarily have no listener.
            }
            try await Task.sleep(until: min(deadline, ContinuousClock.now.advanced(by: pause)),
                                 clock: .continuous)
        }
        throw Expired()
    }

    /// Establishing a fresh login is a separate operation. Its rejection must
    /// never be caught by the retry loop for an expired launch token.
    @MainActor
    static func resume<T: Sendable>(
        after status: Int, pause: Duration = .milliseconds(500),
        renew: @MainActor (Self) async throws -> Void,
        attempt: @MainActor (Self) async throws -> T?
    ) async throws -> T {
        var budget = Self(now: .now, waitingForRelease: status == 409 || status == 503)
        var needsRenewal = status == 401
        var renewed = false
        while budget.canRetry(at: .now) {
            try await Task.sleep(for: pause)
            try Task.checkCancellation()
            guard budget.canRetry(at: .now) else { break }
            if needsRenewal {
                guard !renewed else { throw PlankHTTPError.signInRequired }
                try await renew(budget)
                needsRenewal = false
                renewed = true
            }
            do {
                if let result = try await attempt(budget) { return result }
            } catch let PlankHTTPError.rejected(code, _) where handles(code) {
                needsRenewal = code == 401
                if code == 425 { budget.displayTransition() }
            } catch where transient(error) {
                // Probe a temporarily unavailable worker with the current token.
                continue
            }
        }
        throw Expired()
    }
}
