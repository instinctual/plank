import Foundation

@main
struct PlankVisionNetworkTests {
    static func main() async throws {
        let suite = "plank.vision.network-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let automatic = try PlankVisionNetwork.preference(defaults)
        precondition(automatic == 0)
        defaults.set(false, forKey: PlankVisionNetwork.automaticKey)
        let manual = try PlankVisionNetwork.preference(defaults)
        precondition(manual == 1344)
        for bad in ["", "0", "-1200", "12.3", " 1344", "1199", "65528", "99999999999999"] {
            defaults.set(bad, forKey: PlankVisionNetwork.manualKey)
            precondition((try? PlankVisionNetwork.preference(defaults)) == nil)
        }
        defaults.set("1262", forKey: PlankVisionNetwork.manualKey)
        let smaller = try PlankVisionNetwork.preference(defaults)
        precondition(smaller == 1262)
        defaults.set(true, forKey: PlankVisionNetwork.automaticKey)
        let restored = try PlankVisionNetwork.preference(defaults)
        precondition(restored == automatic)
        precondition(PlankVisionNetwork.manualPayload("1200") == 1200)
        precondition(PlankVisionNetwork.manualPayload("65527") == 65527)

        func payload(_ mtu: UInt32, ipv6: Bool = false, zeroTier: Bool = false, tunnel: Bool = false,
                     configured: Int32 = 0) -> UInt32? {
            let route = PlankVisionRoute(interface_mtu: mtu, ipv6: ipv6, zero_tier: zeroTier, apple_tunnel: tunnel)
            return try? PlankVisionNetwork.select(host: "localhost", route: route, configured: configured).payload
        }
        precondition(payload(1500) == 1452)
        precondition(payload(1500, ipv6: true) == 1432)
        precondition(payload(9000) == 1452)
        precondition(payload(2800, zeroTier: true) == 1344)
        precondition(payload(1310, zeroTier: true) == 1262)
        precondition(payload(1310, ipv6: true, zeroTier: true) == 1242)
        precondition(payload(0) == 1200)
        precondition(payload(0, zeroTier: true) == 1344)
        precondition(payload(1248) == 1200)
        precondition(payload(1247) == nil)
        precondition(payload(1267, ipv6: true) == nil)
        precondition(payload(1200, zeroTier: true) == nil)
        precondition(payload(1310, zeroTier: true, configured: smaller) == 1262)
        precondition(payload(1310, zeroTier: true, configured: 1263) == nil)
        precondition(payload(1500, zeroTier: true, configured: 1400) == 1400)
        let tunnel = PlankVisionRoute(interface_mtu: 2800, ipv6: false, zero_tier: false,
                                      apple_tunnel: plank_vision_is_apple_tunnel("utun12"))
        let tether = try PlankVisionNetwork.select(host: "workstation.example", route: tunnel, configured: automatic)
        precondition(tether.payload == 1344 && tether.routeDescription == "Automatic · Tunnel IPv4 · MTU 2800")
        precondition(payload(1500, tunnel: true) == 1344)
        precondition(payload(1310, tunnel: true) == 1262)
        precondition(payload(1310, ipv6: true, tunnel: true) == 1242)
        precondition(payload(1247, tunnel: true) == nil)
        precondition(payload(0, tunnel: true) == 1200)
        precondition(payload(1500, tunnel: true, configured: 1400) == 1400)
        precondition(payload(1310, tunnel: true, configured: 1344) == nil)

        let first = try await PlankVisionNetwork.resolve(host: "localhost", port: 28989, configured: automatic)
        precondition(first.host == "127.0.0.1" && first.payload == 1452)
        let second = try await PlankVisionNetwork.resolve(host: "::1", port: 28989, configured: manual)
        precondition(second.host == "::1" && second.payload == 1344)
        precondition(first.summary.contains("Automatic") && second.summary.contains("Manual"))
        print("Vision QUIC payload preferences, route selection and loopback resolution passed.")
    }
}
