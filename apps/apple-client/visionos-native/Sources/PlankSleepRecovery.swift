import Foundation

/// Window lifecycle and network failure callbacks may arrive in either order
/// after suspension. This state never survives a closed window or app launch.
struct PlankSleepRecovery {
    typealias Instant = ContinuousClock.Instant
    static let lifetime: Duration = .seconds(300)
    private var inactiveSince: Instant?
    private(set) var active = true
    private(set) var deadline: Instant?
    private var returned: Instant?
    private var backgrounded = false
    private var grant: PlankWakeGrant?
    private(set) var waiting = false
    var issued: Bool { grant != nil || waiting }

    mutating func begin(_ value: PlankWakeGrant?) {
        grant = value
        if active {
            deadline = nil
            backgrounded = false
        }
        returned = nil
        waiting = false
    }

    mutating func away(background: Bool, now: Instant) {
        active = false
        // A window may have lost focus much earlier than the actual lock.
        // Repeated lock or scene notifications never extend a parked session.
        if deadline == nil || (!waiting && (returned != nil || (background && !backgrounded))) {
            inactiveSince = now
            deadline = now.advanced(by: Self.lifetime)
            returned = nil
        }
        backgrounded = backgrounded || background
    }

    /// A short focus change from looking at an ornament needs no new IDR.
    mutating func foreground(now: Instant) -> Bool {
        guard !active else { return false }
        active = true
        returned = now
        let refresh = backgrounded || inactiveSince.map { $0.duration(to: now) >= .seconds(1) } == true
        inactiveSince = nil
        backgrounded = false
        if !refresh && !waiting {
            deadline = nil
            returned = nil
        }
        return refresh && !waiting
    }

    private func duringWake(_ now: Instant) -> Bool {
        !active || returned.map { now < $0.advanced(by: .seconds(12)) } == true
    }

    /// A suspended app can learn about a lost connection either before the
    /// expiry timer fires or after waking up with the deadline already past.
    func signInMessage(now: Instant) -> String {
        if issued, let deadline, now >= deadline, waiting || duringWake(now) {
            return "Your session timed out while you were away. Sign in again to reconnect."
        }
        if waiting {
            return "PLANK couldn’t resume your desktop. Sign in again to reconnect."
        }
        return "The connection to your workstation was lost. Sign in again to reconnect."
    }

    mutating func lost(now: Instant) -> Bool {
        guard grant != nil, let deadline, now < deadline, !waiting, duringWake(now) else { return false }
        waiting = true
        return true
    }

    mutating func take(now: Instant) -> PlankWakeGrant? {
        guard waiting, active, let deadline, now < deadline else { return nil }
        defer { grant = nil }
        return grant
    }

    /// Retry readiness and temporary network unavailability only. A denial,
    /// changed identity or malformed reply ends this attempt immediately.
    @MainActor static func exchange(until deadline: Instant,
                         operation: () async throws -> PlankAuthentication?) async throws -> PlankAuthentication {
        var delay = 250
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            do {
                if let authentication = try await operation() {
                    try Task.checkCancellation()
                    guard ContinuousClock.now < deadline else { break }
                    return authentication
                }
            } catch PlankHTTPError.rejected(503, _) {
                // The previous media owner can still be draining.
            } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost,
                                                  .cannotConnectToHost, .timedOut, .dnsLookupFailed,
                                                  .cannotFindHost].contains(error.code) {
                // Wi-Fi or the overlay route may take a moment to return.
            }
            try await Task.sleep(until: min(deadline, ContinuousClock.now.advanced(by: .milliseconds(delay))),
                                 clock: .continuous)
            delay = min(delay * 2, 5000)
        }
        throw PlankHTTPError.signInRequired
    }
}
