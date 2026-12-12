// SPDX-License-Identifier: GPL-3.0-or-later
// swiftc -Onone -parse-as-library ../shared/Services/PlankRelayApprovalRoutes.swift \
//   Tests/PlankRelayApprovalRoutesTests.swift -o out && out
import Foundation
import Network

@main
@MainActor
enum PlankRelayApprovalRoutesTests {
    static var checks = 0

    static func check(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, message)
    }

    static func main() async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        let unused: @MainActor (String) -> Void = { _ in preconditionFailure("unexpected discard") }
        let routeErrors: [Error] = [
            PlankRelayError.connectionTimedOut, PlankRelayError.connectionClosed,
            NWError.posix(.ECONNREFUSED), NWError.posix(.ECONNRESET),
            NWError.posix(.ECONNABORTED), NWError.posix(.ENETUNREACH),
            NWError.posix(.EHOSTUNREACH), NWError.posix(.EHOSTDOWN),
            NWError.posix(.ENETDOWN), NWError.posix(.ENETRESET),
            NWError.posix(.ETIMEDOUT), NWError.posix(.EADDRNOTAVAIL),
            NWError.posix(.EPIPE), NWError.posix(.ENOTCONN), NWError.dns(-65538),
        ]
        for error in routeErrors {
            var attempts: [Int] = []
            let result: String = try await PlankRelayApprovalRoutes.connect(
                routes: [1, 2, 3], until: deadline, discard: unused) { route in
                attempts.append(route)
                if route == 1 { throw error }
                return "connection"
            }
            check(result == "connection", "alternate route must succeed after \(error)")
            check(attempts == [1, 2], "ordered routes stop after success")
        }

        let terminalErrors: [Error] = [
            PlankRelayError.crypto,
            PlankRelayError.keychain(-1), PlankRelayError.random,
            CancellationError(), NWError.posix(.ECANCELED),
            NWError.posix(.ENOMEM), NWError.tls(-9807),
            NSError(domain: "unexpected", code: 1),
        ]
        for error in terminalErrors {
            var attempts: [Int] = []
            do {
                let _: String = try await PlankRelayApprovalRoutes.connect(
                    routes: [1, 2], until: deadline, discard: unused) { route in
                    attempts.append(route)
                    throw error
                }
                preconditionFailure("terminal connection failure must escape")
            } catch {
                check(attempts == [1], "terminal failure cannot try another identity/address")
            }
        }

        var exhausted: [Int] = []
        do {
            let _: String = try await PlankRelayApprovalRoutes.connect(
                routes: [1, 2], until: deadline, discard: unused) { route in
                exhausted.append(route)
                throw NWError.posix(route == 1 ? .ECONNREFUSED : .EHOSTUNREACH)
            }
            preconditionFailure("exhausted routes cannot connect")
        } catch let error as NWError {
            check(error == .posix(.EHOSTUNREACH), "preserve the final native network error")
            check(exhausted == [1, 2], "each route attempted exactly once")
        }

        // A connection that finishes during cancellation must close without
        // sending the one-time proof or starting another connection.
        let lateResult = Task { @MainActor in
            var attempts = 0
            var discarded = [String]()
            do {
                let _: String = try await PlankRelayApprovalRoutes.connect(
                    routes: [1, 2], until: deadline, discard: { discarded.append($0) }) { _ in
                    attempts += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                    return "late connection"
                }
                preconditionFailure("canceled attempt must discard a late connection")
            } catch is CancellationError {
                check(discarded == ["late connection"], "release late connection")
                check(attempts == 1, "cancel cannot start an alternate attempt")
            }
        }
        try await lateResult.value
        do {
            let _: String = try await PlankRelayApprovalRoutes.connect(
                routes: [1], until: .now, discard: unused) { _ in
                preconditionFailure("the deadline must stop new connections")
            }
            preconditionFailure("expired deadline accepted")
        } catch PlankRelayError.connectionTimedOut {}

        do {
            let _: String = try await PlankRelayApprovalRoutes.connect(
                routes: [], until: deadline, discard: unused) { _ in
                preconditionFailure("empty route list cannot start an attempt")
            }
            preconditionFailure("empty routes cannot connect")
        } catch PlankRelayError.connectionTimedOut {
            check(true, "empty routes retain the existing unreachable outcome")
        }
        print("PlankRelayApprovalRoutesTests: \(checks) checks passed")
    }
}
