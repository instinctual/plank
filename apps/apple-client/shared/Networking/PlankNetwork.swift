import Foundation

/// One route per connection. Display changes can retry the launch,
/// but the Host and the QUIC endpoint must see the same payload ceiling.
struct PlankNetwork: Sendable {
    static let automaticKey = "plank.vision.automaticQuicMTU"
    static let manualKey = "plank.vision.quicUdpPayload"
    static let manualDefault = String(PLANK_QUIC_ZEROTIER_PAYLOAD)
    static let manualHint = "Enter a whole number from \(PLANK_QUIC_MIN_PAYLOAD) to \(PLANK_QUIC_MAX_PAYLOAD) bytes."

    let host: String
    let payload: UInt32
    let routeDescription: String
    // Keep the interface measurement in diagnostics. Video Details shows
    // the QUIC payload confirmed by the Host alongside the route description.
    private let interfaceMTU: UInt32
    var summary: String {
        let mtu = interfaceMTU == 0 ? "unknown" : String(interfaceMTU)
        return "QUIC UDP \(payload) B · \(routeDescription) · interface MTU \(mtu)"
    }

    struct NetworkError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func manualPayload(_ text: String) -> Int32? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int32(text),
              (Int32(PLANK_QUIC_MIN_PAYLOAD)...Int32(PLANK_QUIC_MAX_PAYLOAD)).contains(value) else { return nil }
        return value
    }

    static func preference(_ defaults: UserDefaults = .standard) throws -> Int32 {
        guard defaults.object(forKey: automaticKey) as? Bool == false else { return 0 }
        guard let value = manualPayload(defaults.string(forKey: manualKey) ?? manualDefault) else {
            throw NetworkError(message: "Invalid manual QUIC UDP payload. \(manualHint)")
        }
        return value
    }

    static func select(host: String, route: PlankVisionRoute, configured: Int32) throws -> Self {
        let payload = plank_vision_quic_payload(configured, route)
        let family = route.ipv6 ? "IPv6" : "IPv4"
        guard payload != 0 else {
            let overhead = plank_quic_route_overhead(route.ipv6)
            let minimum = UInt32(PLANK_QUIC_MIN_PAYLOAD) + overhead
            if route.interface_mtu != 0 && route.interface_mtu < minimum {
                throw NetworkError(message: "The network interface MTU is \(route.interface_mtu) bytes. PLANK needs at least \(minimum) bytes for \(family).")
            }
            throw NetworkError(message: "The manual QUIC UDP payload exceeds the safe limit for this connection. Choose Automatic or a smaller value in Network settings.")
        }
        let mode = configured == 0 ? "Automatic" : "Manual"
        let link = route.zero_tier ? "ZeroTier \(family)" : route.apple_tunnel ? "Tunnel \(family)" : family
        return Self(host: host, payload: UInt32(payload),
                    routeDescription: "\(mode) · \(link)", interfaceMTU: route.interface_mtu)
    }

    static func resolve(host: String, port: UInt16, configured: Int32) async throws -> Self {
        // getaddrinfo may block. Keep it off the main actor and Swift's cooperative pool.
        let network: Self = try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    var route = PlankVisionRoute()
                    var address = [CChar](repeating: 0, count: 64)
                    guard plank_vision_resolve_route(host, port, &address, address.count, &route) == 0 else {
                        throw NetworkError(message: "Unable to resolve the workstation address for streaming.")
                    }
                    let numeric = address.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
                    return try Self.select(host: numeric, route: route, configured: configured)
                })
            }
        }
        try Task.checkCancellation()
        return network
    }
}
