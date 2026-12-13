// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network

@MainActor
enum PlankTabletStatusProbe {
    static func selectedRelay() -> PlankRegisteredRelay? {
#if PLANK_NATIVE_MAC_WACOM
        guard PlankMacTabletSource.saved.usesRegisteredRelay else { return nil }
#endif
        guard let relay = PlankRelayKeys.relayRegistry().activeRelay,
              PlankRelayKeys.sessionRelayConfigured() else { return nil }
        return relay
    }

    static func check(_ relay: PlankRegisteredRelay) async -> PlankTabletAvailability {
        // Honor the user's transport choice. Only use saved endpoints, never
        // discover another relay or consume its one-time registration ticket.
        for route in relay.connectionRoutes {
            guard !Task.isCancelled else { break }
            do { return try await status(route) } catch { continue }
        }
        return .unreachable
    }

    private static func status(_ route: PlankRelayDrawingRoute) async throws -> PlankTabletAvailability {
        var request = Data()
        let transport: any PlankRelayByteTransport
        let deadline: ContinuousClock.Instant
        switch route {
        case let .network(network):
            // Setup has a separate listener from raw drawing (28990).
            let host = NWEndpoint.Host(network.address)
            transport = PlankRelayTCPTransport(endpoint: .hostPort(host: host, port: 28991))
            request.append(contentsOf: "PLTRTCP1".utf8)
            request.append(1)
            deadline = .now + .milliseconds(1200)
        case let .bluetooth(identifier):
            transport = PlankRelayBluetoothTransport(identifier: identifier, channel: .status)
            deadline = .now + .seconds(8)
        }
        let payload = Data(#"{"version":1,"id":1,"op":"status"}"#.utf8)
        request.append(UInt8(payload.count))
        request.append(0)
        request.append(payload)
        let stream = PlankRelayRequestStream(transport: transport)
        defer { stream.cancel() }
        try await stream.connect(deadline: deadline)
        let timeout = Task {
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            stream.cancel()
        }
        defer { timeout.cancel() }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await stream.send(request)
            var record = PlankTabletAvailability.Record()
            while true {
                try Task.checkCancellation()
                if let result = try record.append(try await stream.receive()) { return result }
            }
        } onCancel: { stream.cancel() }
    }
}
