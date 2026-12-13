import Foundation

/// Evidence from this exact authenticated login-screen launch. No password or
/// bearer token belongs here. A notice alone is never evidence of replacement.
struct PlankLinuxGreeter: Sendable {
    let certificate: String
    let worker: UUID
    private static let required = PlankTopology.desktopHandoff | PlankTopology.authenticatedStage |
                                  PlankTopology.workerInstance

    static func workerID(_ raw: String?) -> UUID? {
        guard let raw, let id = UUID(uuidString: raw),
              id.uuidString != "00000000-0000-0000-0000-000000000000" else { return nil }
        return id
    }

    init?(authentication: PlankAuthentication, features: Int, launch: PlankLaunchCredentials) {
        guard !launch.macDesktop, authentication.desktopStage == "greeter",
              features & Self.required == Self.required, let worker = launch.workerInstance else { return nil }
        self.worker = worker
        certificate = launch.certificateSHA256.lowercased()
    }

    func replaced(by fields: [String: String], hostID: String) throws -> Bool {
        guard !hostID.isEmpty, fields["uniqueid"] == hostID, fields["PlankAuth"] == "1",
              let flags = Int(fields["PlankFeatureFlags"] ?? ""), flags >= 0,
              flags & Self.required == Self.required,
              let current = Self.workerID(fields["PlankWorkerInstance"]) else {
            throw PlankHTTPError.signInRequired
        }
        return current != worker
    }
}

/// Window lifecycle and network failure callbacks may arrive in either order
/// after suspension. This state never survives a closed window or app launch.
struct PlankSessionRecovery {
    typealias Instant = ContinuousClock.Instant
    static let lifetime: Duration = .seconds(300)
    private var inactiveSince: Instant?
    private(set) var active = true
    private(set) var deadline: Instant?
    private var returned: Instant?
    private var backgrounded = false
    private var grant: PlankWakeGrant?
    private var setup: PlankAuthentication?
    var setupReady: Bool { setup != nil }

    // The ticket has already been spent by the Host. A focus change during
    // the POST can defer launch, but can never authorize a second redemption.
    mutating func redeemed(_ value: PlankAuthentication, requestedAt: Instant) {
        guard waiting, let deadline, setup == nil else { return }
        setup = value
        self.deadline = min(deadline, requestedAt.advanced(by: .seconds(30)))
    }

    mutating func launchWhenActive(now: Instant) -> PlankAuthentication? {
        guard waiting, active, let deadline, now < deadline else { return nil }
        defer { setup = nil }
        return setup
    }

    private enum Interruption { case network, sleep }
    private var interruption: Interruption?
    var waiting: Bool { interruption != nil }
    var issued: Bool { grant != nil || waiting }

    mutating func begin(_ value: PlankWakeGrant?) {
        grant = value
        setup = nil
        if active {
            deadline = nil
            backgrounded = false
        }
        returned = nil
        interruption = nil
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
        if setupReady, let deadline, now >= deadline {
            return "Your reconnect approval expired. Sign in again to reconnect."
        }
        if interruption == .network, let deadline, now >= deadline {
            return "PLANK couldn’t reconnect within five minutes. Sign in again to continue."
        }
        if issued, let deadline, now >= deadline, waiting || duringWake(now) {
            return "Your session timed out while you were away. Sign in again to reconnect."
        }
        if waiting {
            return "PLANK couldn’t resume your desktop. Sign in again to reconnect."
        }
        return "This session can’t reconnect automatically. Sign in again to continue."
    }

    mutating func lost(now: Instant) -> Bool {
        guard grant != nil, !waiting else { return false }
        if duringWake(now) {
            // Sleep already used part (or all) of the recovery time. The
            // receiver may report that loss just after the window awakens.
            guard let deadline, now < deadline else { return false }
            interruption = .sleep
        } else {
            // An active stream can lose its route without any scene change.
            // An unrelated earlier focus change must not shorten this wait.
            deadline = now.advanced(by: Self.lifetime)
            interruption = .network
        }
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
