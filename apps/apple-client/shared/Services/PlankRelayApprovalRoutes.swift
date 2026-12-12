// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network
import Security

enum PlankRelayError: LocalizedError {
    case keychain(OSStatus)
    case random
    case crypto
    case connectionClosed
    case connectionTimedOut

    var errorDescription: String? {
        switch self {
        case let .keychain(status): "Relay trust storage failed (\(status))."
        case .random: "Could not generate a secure Relay key."
        case .crypto: "The Relay approval exchange failed verification."
        case .connectionClosed: "The tablet Relay closed the connection."
        case .connectionTimedOut: "The Relay could not be reached at the network address Relay Setup provided."
        }
    }
}

/// Address failures may try the next advertised route. Verification, storage,
/// cancellation and TLS failures cannot be repaired by changing an address.
@MainActor
enum PlankRelayApprovalRoutes {
    private static func canTryNextRoute(after error: Error) -> Bool {
        if let relay = error as? PlankRelayError {
            switch relay {
            case .connectionTimedOut, .connectionClosed: return true
            default: return false
            }
        }
        guard let network = error as? NWError else { return false }
        switch network {
        case let .posix(code):
            switch code {
            case .ECONNREFUSED, .ECONNRESET, .ECONNABORTED, .ENETUNREACH,
                 .EHOSTUNREACH, .EHOSTDOWN, .ENETDOWN, .ENETRESET,
                 .ETIMEDOUT, .EADDRNOTAVAIL, .EPIPE, .ENOTCONN:
                return true
            default: return false
            }
        case .dns: return true
        case .tls: return false
        default: return false
        }
    }

    /// Retry only connection establishment. The single-use enrollment proof
    /// must run once, outside this loop, even if its reply never arrives.
    static func connect<Route, Value>(routes: [Route], until deadline: ContinuousClock.Instant,
                                     discard: @MainActor (Value) -> Void,
                                     attempt: @MainActor (Route) async throws -> Value) async throws -> Value {
        var lastError: Error = PlankRelayError.connectionTimedOut
        for route in routes {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { break }
            do {
                let value = try await attempt(route)
                if Task.isCancelled {
                    discard(value)
                    throw CancellationError()
                }
                return value
            } catch {
                try Task.checkCancellation()
                guard canTryNextRoute(after: error) else { throw error }
                lastError = error
            }
        }
        throw lastError
    }
}
