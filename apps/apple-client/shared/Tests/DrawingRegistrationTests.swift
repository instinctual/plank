// SPDX-License-Identifier: GPL-3.0-or-later
// Run from visionos-native with swiftc -Onone -parse-as-library
// ../../avp-relay/shared/registration/*.swift Tests/DrawingRegistrationTests.swift -o out
import Foundation
#if canImport(RelaySetupKit)
@testable import RelaySetupKit
#endif

@main
@MainActor
enum DrawingRegistrationTests {
    static var checks = 0
    static func check(_ condition: Bool, _ message: String) {
        checks += 1
        precondition(condition, message)
    }
    static func refused(_ message: String, _ operation: () throws -> Void) {
        do { try operation(); preconditionFailure(message) }
        catch { checks += 1 }
    }
    static func main() throws {
#if PLANK_DEVELOPMENT_PAIR
        let suffix = "-dev"
        check(DrawingAppLinks.registrationService == "la.instinctual.PLANK.Dev.DrawingRegistration", "development receipt group")
#else
        let suffix = ""
        check(DrawingAppLinks.registrationService == "la.instinctual.PLANK.DrawingRegistration", "production receipt group")
#endif
        check(RelaySetupLink.open.absoluteString == "plank-relay-setup\(suffix)://open", "plain Setup launch")
        check(RelaySetupLink.vision.absoluteString == "plank-vision\(suffix)://open", "plain Vision launch")
        let request = try DrawingRegistrationRequest(requestID: String(repeating: "1", count: 32),
            clientIdentity: String(repeating: "2", count: 64), handoff: "e30")
        check(request.handoffURL.scheme == "plank-vision" + suffix, "use the matching descriptor format")
        check(PlankDrawingHandoffContract.maxURLBytes == 5490 + suffix.utf8.count, "preserve the handoff payload limit")
        for id in ["", String(repeating: "0", count: 32), String(repeating: "A", count: 32), "../request"] {
            refused("invalid request id") { _ = try DrawingRegistrationRequest(requestID: id, clientIdentity: request.clientIdentity, handoff: request.handoff) }
        }
        for handoff in ["", "a", "e30=", "e%33%30", String(repeating: "x", count: 5463)] {
            refused("bounded canonical handoff envelope") { _ = try DrawingRegistrationRequest(requestID: request.requestID, clientIdentity: request.clientIdentity, handoff: handoff) }
        }
        let now = Date(timeIntervalSince1970: 1_000)
        let identity = String(repeating: "3", count: 64)
        typealias Ticket = DrawingRegistrationReceipt.Ticket
        let ticket = Ticket(request: request, drawingIdentity: identity, now: now)
        check(ticket.matches(requestID: "11111111-1111-1111-1111-111111111111", identity: identity),
              "descriptor UUID and proof nonce are bound")
        check(!ticket.matches(requestID: String(repeating: "4", count: 32), identity: identity), "substituted nonce")
        check(!ticket.matches(requestID: request.requestID, identity: request.clientIdentity), "substituted drawing identity")
        let client = request.clientIdentity
        check(ticket.valid(for: client, now: now), "valid on creation")
        check(ticket.valid(for: client, now: now.addingTimeInterval(119)), "valid before expiry")
        check(!ticket.valid(for: client, now: now.addingTimeInterval(120)), "expired after two minutes")
        check(!ticket.valid(for: client, now: now.addingTimeInterval(-1)), "future ticket refused")
        check(!ticket.valid(for: identity, now: now), "other client refused")
        for invalid in [client, String(repeating: "0", count: 64), "unknown"] {
            check(!Ticket(request: request, drawingIdentity: invalid, now: now).valid(for: client, now: now),
                  "invalid relay or client collision refused")
        }
        let encoded = try JSONEncoder().encode(ticket)
        check(try JSONDecoder().decode(Ticket.self, from: encoded) == ticket, "survives a cold launch")
        let corrupt = String(decoding: encoded, as: UTF8.self).replacingOccurrences(of: request.requestID, with: "bad")
        refused("decode also enforces bounds") { _ = try JSONDecoder().decode(Ticket.self, from: Data(corrupt.utf8)) }
        let saved = DrawingRegistrationReceipt.Saved(identity: identity, transport: .bluetooth, selected: false,
                                                      client: client, requestID: request.requestID)
        typealias Hint = DrawingRegistrationReceipt.BluetoothHint
        let peripheral = UUID()
        let hint = Hint(peripheral, for: saved)!
        check(try JSONDecoder().decode(Hint.self, from: JSONEncoder().encode(hint)) == hint, "Bluetooth route round trip")
        check(hint.matches(.init(identity: identity, transport: .network, selected: true,
                                  client: client, requestID: request.requestID)), "route does not choose a transport")
        check(!hint.matches(.init(identity: identity, transport: .automatic, selected: true,
                                   client: client, requestID: nil)), "ignore a route from a different registration")
        let other = String(repeating: "4", count: 64)
        check(!hint.matches(.init(identity: other, transport: .automatic, selected: true,
                                   client: client, requestID: request.requestID)), "wrong relay")
        check(!hint.matches(.init(identity: identity, transport: .automatic, selected: true,
                                   client: other, requestID: request.requestID)), "wrong client")
        check(Hint(UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, for: saved) == nil,
              "a network address cannot supply a Bluetooth route")
        refused("a hint cannot enroll a client") {
            _ = try JSONDecoder().decode(Ticket.self, from: JSONEncoder().encode(hint))
        }
        let summary = try JSONEncoder().encode(saved)
        check(try JSONDecoder().decode(DrawingRegistrationReceipt.Saved.self, from: summary) == saved,
              "selection and verified receipt survive relaunch")
        refused("display status never grants authorization") { _ = try JSONDecoder().decode(Ticket.self, from: summary) }
        print("DrawingRegistrationTests: \(checks) checks passed")
    }
}
