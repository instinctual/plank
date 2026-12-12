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
}

extension PlankSessionStartupDeadline {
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
}
