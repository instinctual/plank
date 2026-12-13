// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network

@MainActor
enum PlankRelayEnrollmentProof {
    static func publicIdentity(for privateKey: Data) throws -> String {
        var publicKey = [UInt8](repeating: 0, count: 32)
        guard privateKey.count == 32, privateKey.withUnsafeBytes({ bytes in
            pltr_noise_public_key(bytes.bindMemory(to: UInt8.self).baseAddress, &publicKey)
        }) == 0 else { throw PlankRelayError.crypto }
        return Data(publicKey).hexadecimalText
    }

    static func prove(_ request: DrawingRegistrationRequest,
                      descriptor: PlankDrawingHandoffDescriptor) async throws -> String {
        guard let target = Data(hexadecimal: descriptor.drawingIdentity), target.count == 32,
              let id = Data(hexadecimal: request.requestID), id.count == 16 else {
            throw DrawingRegistrationError.invalidRequest
        }
        let privateKey = try PlankRelayKeys.clientPrivateKey()
        guard try publicIdentity(for: privateKey) == request.clientIdentity else {
            throw DrawingRegistrationError.invalidRequest
        }
        let routeDeadline = ContinuousClock.now + .seconds(40)
        let routes = descriptor.routes.map(PlankRelayDrawingRoute.network) +
            (descriptor.bluetoothIdentifier.map { [PlankRelayDrawingRoute.bluetooth($0)] } ?? [])
        let stream: PlankRelayRequestStream = try await PlankRelayApprovalRoutes.connect(
            routes: routes, until: routeDeadline, discard: { $0.cancel() }
        ) { route in
            let transport: any PlankRelayByteTransport
            let connectionDeadline: ContinuousClock.Instant
            switch route {
            case let .network(network):
                guard let port = NWEndpoint.Port(rawValue: network.port) else { throw PlankRelayError.connectionTimedOut }
                transport = PlankRelayTCPTransport(endpoint: .hostPort(host: NWEndpoint.Host(network.address), port: port))
                connectionDeadline = min(routeDeadline, ContinuousClock.now + .seconds(6))
            case let .bluetooth(identifier):
                transport = PlankRelayBluetoothTransport(identifier: identifier)
                connectionDeadline = routeDeadline
            }
            let stream = PlankRelayRequestStream(transport: transport)
            do {
                try await stream.connect(deadline: connectionDeadline)
                return stream
            } catch {
                stream.cancel()
                throw error
            }
        }
        defer { stream.cancel() }
        try await proveConnected(stream, privateKey: privateKey, target: target, requestID: id)
        return descriptor.drawingIdentity
    }

    /// The cable substitutes for Setup only on the first wired connection.
    /// A bounded prepare returns a public key; prove it over the same interface
    /// before it can enter the registry. No management credentials are involved.
    static func proveDirectUSB(interface: NWInterface, peer: String, fingerprint: String) async throws -> (Data, UInt16) {
        func stream(_ port: NWEndpoint.Port) -> PlankRelayRequestStream {
            PlankRelayRequestStream(transport: PlankRelayTCPTransport(
                endpoint: .hostPort(host: NWEndpoint.Host(peer), port: port), interface: interface))
        }
        let privateKey = try PlankRelayKeys.clientPrivateKey()
        guard let client = Data(hexadecimal: try publicIdentity(for: privateKey)) else { throw PlankRelayError.crypto }
        let id = withUnsafeBytes(of: UUID().uuid) { Data($0) }
        let prepare = stream(28991)
        let deadline = ContinuousClock.now + .seconds(3)
        let timeout = Task {
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            prepare.cancel()
        }
        defer { timeout.cancel(); prepare.cancel() }
        let (pin, port) = try await withTaskCancellationHandler {
            var record = PlankDirectUSB(requestID: id)
            try await prepare.connect(deadline: deadline)
            try await prepare.send(record.request(publicKey: client))
            while true {
                try Task.checkCancellation()
                if let reply = try record.append(try await prepare.receive(), peer: peer) { return reply }
            }
        } onCancel: { prepare.cancel() }
        guard PlankRelayDiscovery.fingerprint(pin) == fingerprint, let targetPort = NWEndpoint.Port(rawValue: port) else {
            throw DrawingRegistrationError.invalidRequest
        }
        try Task.checkCancellation()
        let proof = stream(targetPort)
        defer { proof.cancel() }
        try await proof.connect(deadline: deadline)
        try await proveConnected(proof, privateKey: privateKey, target: pin, requestID: id)
        return (pin, port)
    }

    private static func proveConnected(_ stream: PlankRelayRequestStream, privateKey: Data,
                                      target: Data, requestID: Data) async throws {
        let codec = privateKey.withUnsafeBytes { privateBytes in
            target.withUnsafeBytes { targetBytes in
                requestID.withUnsafeBytes { id in
                    pltr_client_enrollment_create(privateBytes.bindMemory(to: UInt8.self).baseAddress,
                        targetBytes.bindMemory(to: UInt8.self).baseAddress, id.bindMemory(to: UInt8.self).baseAddress)
                }
            }
        }
        guard let codec else { throw PlankRelayError.crypto }
        defer { pltr_client_enrollment_destroy(codec) }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(12))
            if !Task.isCancelled { stream.cancel() }
        }
        defer { timeout.cancel() }
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            var output = [UInt8](repeating: 0, count: 256)
            var written = 0
            guard pltr_client_enrollment_start(codec, &output, output.count, &written) == 0 else {
                throw PlankRelayError.crypto
            }
            try await stream.send(Data(output.prefix(written)))
            while true {
                try Task.checkCancellation()
                let bytes = try await stream.receive()
                var offset = 0
                while offset < bytes.count {
                    var consumed = 0
                    let result = bytes.withUnsafeBytes { input in
                        pltr_client_enrollment_receive(codec,
                            input.bindMemory(to: UInt8.self).baseAddress!.advanced(by: offset), bytes.count-offset,
                            &consumed, &output, output.count, &written)
                    }
                    guard result >= 0, consumed > 0, consumed <= bytes.count-offset else {
                        throw DrawingRegistrationError.invalidRequest
                    }
                    offset += consumed
                    // Cancel can win before the commit confirmation is sent.
                    try Task.checkCancellation()
                    if written > 0 { try await stream.send(Data(output.prefix(written))) }
                    if result == 2 {
                        guard offset == bytes.count else { throw DrawingRegistrationError.invalidRequest }
                        return
                    }
                }
            }
        } onCancel: { stream.cancel() }
    }
}


// A short connection shared by read-only status and one-use enrollment.
// Neither request takes the drawing lease.
final class PlankRelayRequestStream: @unchecked Sendable {
    let transport: any PlankRelayByteTransport
    private let queue = DispatchQueue(label: "la.instinctual.plank.relay-request")
    private let lock = NSLock()
    private var waiter: PlankRelayConnectWaiter?
    init(transport: any PlankRelayByteTransport) { self.transport = transport }
    func connect(deadline: ContinuousClock.Instant) async throws {
        let timeout = Task {
            try? await Task.sleep(until: deadline, clock: .continuous)
            if !Task.isCancelled { cancel() }
        }
        defer { timeout.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let pending = PlankRelayConnectWaiter(continuation)
                lock.withLock { waiter = pending }
                if Task.isCancelled { cancel(); return }
                transport.start(queue: queue,
                    ready: { pending.finish(.success(())) },
                    failed: { pending.finish(.failure($0)) })
            }
        } onCancel: { self.cancel() }
    }
    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            transport.send(data) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }
    func receive() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            transport.receive { data, closed, error in
                if let error { continuation.resume(throwing: error) }
                else if let data, !data.isEmpty { continuation.resume(returning: data) }
                else { continuation.resume(throwing: PlankRelayError.connectionClosed) }
            }
        }
    }
    func cancel() {
        lock.withLock { waiter }?.finish(.failure(PlankRelayError.connectionTimedOut))
        transport.cancel()
    }
}

private final class PlankRelayConnectWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?

    init(_ continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    @discardableResult
    func finish(_ result: Result<Void, Error>) -> Bool {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
        return pending != nil
    }
}
