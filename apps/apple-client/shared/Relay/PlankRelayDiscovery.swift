// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network

/// A session-local endpoint. Bonjour hints never replace the saved routes or
/// authorize a different relay. The drawing handshake still checks the pin.
enum PlankRelayDestination: Sendable {
    case network(NWEndpoint.Host, NWEndpoint.Port, String)
    case bluetooth(UUID)

    init?(_ route: PlankRelayDrawingRoute) {
        switch route {
        case let .bluetooth(id): self = .bluetooth(id)
        case let .network(address):
            guard let port = NWEndpoint.Port(rawValue: address.port) else { return nil }
            self = .network(NWEndpoint.Host(address.address), port, route.label)
        }
    }

    var label: String {
        switch self {
        case let .network(_, _, label): label
        case .bluetooth: "Bluetooth"
        }
    }
}

enum PlankRelayDiscovery {
    private static let type = "_plank-tablet._tcp"
    private static let domain = "local."

    // The Linux publisher and the clients use the same BLAKE2b-256 prefix.
    static func fingerprint(_ pin: Data) -> String? {
        guard pin.count == 32 else { return nil }
        var rid = [UInt8](repeating: 0, count: 8)
        guard pltr_discovery_id(Array(pin), &rid) == 0 else { return nil }
        return Data(rid).hexadecimalText
    }

    static func destinations(for relay: PlankRegisteredRelay, pin: Data) async -> [PlankRelayDestination] {
        guard pin.hexadecimalText == relay.drawingIdentity, let rid = fingerprint(pin) else { return [] }
        let saved = relay.connectionRoutes.compactMap(PlankRelayDestination.init)
        guard relay.transport != .bluetooth, !Task.isCancelled else { return saved }
        let services = await nearby(matching: rid)
        guard !services.isEmpty, !Task.isCancelled else { return saved }
        // Resolve the advertised drawing port and the host for the status
        // listener on the very same interface. Never infer the USB subnet.
        let current = await withTaskGroup(of: (Int, PlankRelayDestination?).self) { group in
            for (index, service) in services.enumerated() {
                group.addTask { (index, service.resolve()) }
            }
            var found: [(Int, PlankRelayDestination)] = []
            for await (index, result) in group {
                if let result { found.append((index, result)) }
            }
            return found.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
        return current + saved
    }

    private struct Service: Sendable {
        let name: String
        let interface: NWInterface?
        var wired: Bool { interface?.type == .wiredEthernet }

        func resolve() -> PlankRelayDestination? {
            var address = [CChar](repeating: 0, count: 1024)
            var rawPort: UInt16 = 0
            guard !Task.isCancelled,
                  plank_vision_resolve_service(name, type, domain, UInt32(interface?.index ?? 0),
                                               &address, address.count, &rawPort, 650) == 0,
                  let target = address.withUnsafeBufferPointer({ String(validatingCString: $0.baseAddress!) }),
                  target.lowercased().hasSuffix(".local"), let port = NWEndpoint.Port(rawValue: rawPort)
            else { return nil }
            return .network(.name(target + ".", interface), port, wired ? "Network · Wired" : "Network")
        }
    }

    // Browse only for the selected identity, once on preflight and again
    // on attach/retry. Routed networks without multicast retain saved hints.
    private static func nearby(matching rid: String) async -> [Service] {
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: type, domain: domain), using: .tcp)
        let (stream, updates) = AsyncStream<[Service]>.makeStream(bufferingPolicy: .bufferingNewest(1))
        browser.browseResultsChangedHandler = { results, _ in
            var matches: [Service] = []
            for result in results {
                guard case let .bonjour(txt) = result.metadata,
                      txt.getEntry(for: "v") == .string("1"),
                      txt.getEntry(for: "rid") == .string(rid),
                      txt.getEntry(for: "pair") == .string("0"),
                      case let .service(name, _, _, interface) = result.endpoint else { continue }
                if let interface {
                    matches.append(Service(name: name, interface: interface))
                } else {
                    for link in result.interfaces {
                        matches.append(Service(name: name, interface: link))
                    }
                    if result.interfaces.isEmpty { matches.append(Service(name: name, interface: nil)) }
                }
            }
            guard !matches.isEmpty else { return }
            matches.sort { $0.wired && !$1.wired }
            updates.yield(Array(matches.prefix(4)))
        }
        browser.stateUpdateHandler = { state in
            switch state {
            case .failed, .cancelled: updates.finish()
            default: break
            }
        }
        browser.start(queue: .global(qos: .userInitiated))
        let timeout = Task {
            try? await Task.sleep(for: .milliseconds(800))
            updates.finish()
        }
        defer { timeout.cancel(); browser.cancel() }
        for await services in stream { return services }
        return []
    }
}
