// SPDX-License-Identifier: GPL-3.0-or-later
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
        check(RelaySetupLink.open.absoluteString == "plank-relay-setup://open", "plain Setup launch")
        check(RelaySetupLink.vision.absoluteString == "plank-vision://open", "plain Vision launch")
        for link in [RelaySetupLink.open, RelaySetupLink.vision] {
            check(link.query == nil && link.fragment == nil, "launches carry no registration data")
        }
        let request = try DrawingRegistrationRequest(requestID: String(repeating: "1", count: 32),
            clientIdentity: String(repeating: "2", count: 64), handoff: "e30")
        let encoded = try JSONEncoder().encode(request)
        check(try JSONDecoder().decode(DrawingRegistrationRequest.self, from: encoded) == request, "request round-trip")
#if canImport(RelaySetupKit)
        let fixture = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PLANK_HANDOFF_FIXTURES"]!)
            .appendingPathComponent("link/valid/minimal.json")
        let data = try Data(contentsOf: fixture)
        func target(_ bytes: Data) throws -> DrawingRegistrationTarget {
            let payload = bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return try DrawingHandoff.registrationTarget(.init(requestID: request.requestID,
                clientIdentity: request.clientIdentity, handoff: payload))
        }
        let parsed = try target(data)
        check(parsed.displayName == "Relay" && parsed.descriptor.routes.count == 1, "real handoff parsed")
        let text = String(decoding: data, as: UTF8.self)
        refused("duplicate handoff member") { _ = try target(Data(text.replacingOccurrences(of: "\"displayName\": \"Relay\"", with: "\"displayName\":\"Relay\",\"displayName\":\"Other\"").utf8)) }
        refused("trailing JSON") { _ = try target(data + Data("{}".utf8)) }
        refused("not a handoff") { _ = try target(Data("{}".utf8)) }
        refused("Client cannot approve its own drawing identity") {
            let payload = data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            _ = try DrawingHandoff.registrationTarget(.init(requestID: request.requestID,
                clientIdentity: parsed.descriptor.drawingIdentity, handoff: payload))
        }
#endif
        print("DrawingRegistrationTests: \(checks) checks passed")
    }
}
