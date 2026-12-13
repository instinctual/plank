import Foundation

@main
struct PlankNetworkTests {
    static func main() async throws {
        let suite = "plank.vision.network-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let automatic = try PlankNetwork.preference(defaults)
        precondition(automatic == 0)
        defaults.set(false, forKey: PlankNetwork.automaticKey)
        let manual = try PlankNetwork.preference(defaults)
        precondition(manual == 1344)
        for bad in ["", "0", "-1200", "12.3", " 1344", "1199", "65528", "99999999999999"] {
            defaults.set(bad, forKey: PlankNetwork.manualKey)
            precondition((try? PlankNetwork.preference(defaults)) == nil)
        }
        defaults.set("1262", forKey: PlankNetwork.manualKey)
        let smaller = try PlankNetwork.preference(defaults)
        precondition(smaller == 1262)
        defaults.set(true, forKey: PlankNetwork.automaticKey)
        let restored = try PlankNetwork.preference(defaults)
        precondition(restored == automatic)
        precondition(PlankNetwork.manualPayload("1200") == 1200)
        precondition(PlankNetwork.manualPayload("65527") == 65527)

        func payload(_ mtu: UInt32, ipv6: Bool = false, zeroTier: Bool = false, tunnel: Bool = false,
                     configured: Int32 = 0) -> UInt32? {
            let route = PlankVisionRoute(interface_mtu: mtu, ipv6: ipv6, zero_tier: zeroTier, apple_tunnel: tunnel)
            return try? PlankNetwork.select(host: "localhost", route: route, configured: configured).payload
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
        let tether = try PlankNetwork.select(host: "workstation.example", route: tunnel, configured: automatic)
        precondition(tether.payload == 1344 && tether.routeDescription == "Automatic · Tunnel IPv4")
        precondition(tether.summary == "QUIC UDP 1344 B · Automatic · Tunnel IPv4 · interface MTU 2800")
        let custom = try PlankNetwork.select(host: "workstation.example", route: tunnel, configured: smaller)
        precondition(custom.payload == 1262 && custom.routeDescription == "Manual · Tunnel IPv4")
        let unknown = PlankVisionRoute(interface_mtu: 0, ipv6: true, zero_tier: false, apple_tunnel: false)
        let fallback = try PlankNetwork.select(host: "::1", route: unknown, configured: automatic)
        precondition(fallback.payload == 1200 && fallback.routeDescription == "Automatic · IPv6")
        precondition(fallback.summary.hasSuffix("interface MTU unknown"))
        precondition(payload(1500, tunnel: true) == 1344)
        precondition(payload(1310, tunnel: true) == 1262)
        precondition(payload(1310, ipv6: true, tunnel: true) == 1242)
        precondition(payload(1247, tunnel: true) == nil)
        precondition(payload(0, tunnel: true) == 1200)
        precondition(payload(1500, tunnel: true, configured: 1400) == 1400)
        precondition(payload(1310, tunnel: true, configured: 1344) == nil)

        let first = try await PlankNetwork.resolve(host: "localhost", port: 28989, configured: automatic)
        precondition(first.host == "127.0.0.1" && first.payload == 1452)
        let second = try await PlankNetwork.resolve(host: "::1", port: 28989, configured: manual)
        precondition(second.host == "::1" && second.payload == 1344)
        precondition(first.summary.contains("Automatic") && second.summary.contains("Manual"))
        print("Vision QUIC payload preferences, route selection and loopback resolution passed.")
    }
}
