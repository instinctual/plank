// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// An interactive sign-in can offer one transfer. A background reconnect
/// receives no confirmation callback and can never authorize a transfer.
typealias PlankConfirmTakeover = @MainActor @Sendable () async throws -> Void

enum PlankTakeoverFailure: LocalizedError {
    case expired, changed, unavailable, denied

    var errorDescription: String? {
        switch self {
        case .expired: "The takeover request expired. Sign in again to continue."
        case .changed: "The active session changed. Connect again to confirm the new session."
        case .unavailable: "The active PLANK session can’t be transferred. Disconnect the other client and try again."
        case .denied: "The Host didn’t allow the transfer. Sign in with the account that owns the active session."
        }
    }
}

/// Keep the opaque stream identity in the authenticated request path. The
/// window sees only its own bookmark name and a one-use decision.
@MainActor
final class PlankSessionTakeover {
    let workstation: String
    private let deadline: ContinuousClock.Instant
    private let answer = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingOldest(1))

    init(workstation: String, timeout: Duration = .seconds(120)) {
        self.workstation = workstation
        deadline = .now.advanced(by: timeout)
    }

    func approve() {
        if ContinuousClock.now < deadline { answer.continuation.yield(()) }
        answer.continuation.finish()
    }

    func wait() async throws {
        try Task.checkCancellation()
        let expiry = Task { [deadline, continuation = answer.continuation] in
            try await Task.sleep(until: deadline, clock: .continuous)
            continuation.finish()
        }
        defer {
            expiry.cancel()
            answer.continuation.finish()
        }
        var iterator = answer.stream.makeAsyncIterator()
        let approved = await iterator.next() != nil
        try Task.checkCancellation()
        guard approved, ContinuousClock.now < deadline else { throw PlankTakeoverFailure.expired }
    }
}
