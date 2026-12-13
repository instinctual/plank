// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

enum PlankRelayTransportTests {
    static func main() throws {
        let identity = "b4805f947954ddad8645c4a87d1bead9bcd2aceb3cacfa133dcdf10f1048191c"
        let management = "6f830f05473e3b6d4654cce8a68af4a0d9c1f01e4701529d5f94eb4532f86b07"
        let uuid = UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!
        let route = PlankDrawingRoute(address: "192.0.2.20", port: 28990, interface: nil, kind: nil)
        precondition(PlankRelayDrawingRoute.network(route).label == "Network")
        let wired = PlankDrawingRoute(address: "192.0.2.21", port: 28990, interface: nil, kind: .wired)
        precondition(PlankRelayDrawingRoute.network(wired).label == "Network · Wired")
        var body: [String: Any] = ["version": 2, "requestID": uuid.uuidString.lowercased(), "displayName": "Studio Relay",
            "managementIdentity": management, "drawingIdentity": identity,
            "drawingProtocol": ["name": "pltr-raw-hid", "version": 1, "rawHID": 1, "linkType": 2],
            "routes": [], "bluetooth": ["linkType": 1, "peripheralIdentifier": uuid.uuidString.lowercased()]]
        func parse(_ value: [String: Any], path: Int = 2) throws -> PlankDrawingHandoffParse {
            let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            let encoded = data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return PlankDrawingHandoffValidator.validateAppLink("plank-vision://handoff/v\(path)?d=\(encoded)")
        }
        let result = try parse(body)
        guard case let .accepted(descriptor) = result else { preconditionFailure("Bluetooth-only v2: \(result)") }
        precondition(descriptor.routes.isEmpty && descriptor.bluetoothIdentifier == uuid)
        precondition((try? parse(body, path: 1)) == .rejected("version.unsupported"))
        body["bluetooth"] = ["linkType": 2, "peripheralIdentifier": uuid.uuidString.lowercased()]
        precondition((try? parse(body)) == .rejected("bluetooth.invalid"))
        body.removeValue(forKey: "bluetooth")
        precondition((try? parse(body)) == .rejected("routes.count"))
        body["bluetooth"] = ["linkType": 1, "peripheralIdentifier": "00000000-0000-0000-0000-000000000000"]
        precondition((try? parse(body)) == .rejected("bluetooth.invalid"))
        var registry = PlankRelayRegistry()
        precondition(!registry.learnBluetooth(uuid, for: identity, desktopSessionActive: false))
        registry.register(PlankDrawingRouteSelection(drawingIdentity: identity, displayName: "Studio Relay", routes: [route]))
        precondition(!registry.learnBluetooth(uuid, for: identity, desktopSessionActive: true))
        precondition(!registry.learnBluetooth(uuid, for: management, desktopSessionActive: false))
        precondition(registry.relays[0].bluetoothIdentifier == nil)
        precondition(registry.learnBluetooth(uuid, for: identity, desktopSessionActive: false))
        precondition(!registry.learnBluetooth(uuid, for: identity, desktopSessionActive: false))
        precondition(registry.isOff && registry.relays.count == 1 && registry.relays[0].routes == [route])
        precondition(registry.relays[0].availableTransports == [.automatic, .bluetooth, .network])
        precondition(PlankRelayRegistryCodec.decode(PlankRelayRegistryCodec.encode(registry)) == registry)
        registry.register(PlankDrawingRouteSelection(drawingIdentity: identity, displayName: "Studio Relay", routes: [route], bluetoothIdentifier: uuid))
        _ = registry.request(.relay(identity), desktopSessionActive: false)
        precondition(registry.activeRelay?.connectionRoutes == [.network(route), .bluetooth(uuid)])
        precondition(registry.activeRelay?.connectionRoute(attempt: 0) == .network(route))
        precondition(registry.activeRelay?.connectionRoute(attempt: 1) == .bluetooth(uuid))
        precondition(registry.activeRelay?.connectionRoute(attempt: 2) == .network(route))
        _ = registry.requestTransport(.bluetooth, identity: identity, desktopSessionActive: true)
        precondition(registry.activeRelay?.transport == .automatic)
        let pending = PlankRelayRegistryCodec.decode(PlankRelayRegistryCodec.encode(registry))!
        precondition(pending.activeRelay?.pendingTransport == .bluetooth && pending.activeRelay?.transport == .automatic)
        precondition(registry.desktopSessionEnded())
        precondition(registry.activeRelay?.connectionRoutes == [.bluetooth(uuid)])
        precondition(registry.activeRelay?.connectionRoute(attempt: 20) == .bluetooth(uuid))
        let restored = PlankRelayRegistryCodec.decode(PlankRelayRegistryCodec.encode(registry))!
        precondition(restored == registry)
        registry.register(PlankDrawingRouteSelection(drawingIdentity: identity, displayName: "Renamed", routes: [route]))
        precondition(registry.activeRelay?.bluetoothIdentifier == uuid && registry.activeRelay?.transport == .bluetooth)
        _ = registry.requestTransport(.network, identity: identity, desktopSessionActive: false)
        precondition(registry.activeRelay?.connectionRoutes == [.network(route)])
        _ = registry.request(.off, desktopSessionActive: false)
        precondition(registry.activeRelay == nil && registry.relays.count == 1)
        var tracker = PlankRelayLinkTracker()
        tracker.apply(.sessionStarted(configured: true))
        precondition(tracker.authenticatedRoute == nil)
        tracker.apply(.authenticatedRoute("Bluetooth")); tracker.apply(.ready)
        precondition(tracker.observation == .connected && tracker.authenticatedRoute == "Bluetooth")
        // A relay handshake can succeed without a tablet ever attaching.
        tracker.apply(.failed)
        precondition(tracker.authenticatedRoute == nil && tracker.observation == .unavailable)
        tracker.apply(.sessionStarted(configured: true))
        tracker.apply(.authenticatedRoute("Network"))
        tracker.apply(.ready)
        tracker.apply(.closed(wasReady: true))
        precondition(tracker.authenticatedRoute == nil)
        if let path = ProcessInfo.processInfo.environment["PLANK_V2_HANDOFF_OUTPUT"] {
            let link = try String(contentsOfFile: path, encoding: .utf8)
            guard case let .accepted(value) = PlankDrawingHandoffValidator.validateAppLink(link) else {
                preconditionFailure("Real Setup link accepted by Client")
            }
            precondition(value.bluetoothIdentifier == uuid && value.routes.isEmpty)
        }
        print("PlankRelayTransportTests: passed")
    }
}
