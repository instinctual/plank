import Foundation
import Network

// All codec calls and socket writes run on one serial queue. Host control
// callbacks only enqueue work here, preserving their arrival order.
final class PlankRelayLiveLink: @unchecked Sendable {
    private enum Message {
        static let sessionReady: UInt16 = 2
        static let sessionActive: UInt16 = 3
        static let sessionEnd: UInt16 = 6
        static let hostFrame: UInt16 = 7
        static let clientFrame: UInt16 = 8
        static let status: UInt16 = 9
        static let ping: UInt16 = 10
        static let pong: UInt16 = 11
        static let goodbye: UInt16 = 12
        static let route: UInt16 = 13
        static let routeAck: UInt16 = 14
        static let input: UInt16 = 15
    }

    private let queue: DispatchQueue
    private let connection: any PlankRelayByteTransport
    private let bluetooth: Bool
    private let label: String
    private let onUnexpectedClose: @Sendable (PlankRelayCloseReason) -> Void
    private var target: PlankRelaySessionBridge?
    private var route = PlankRelayRoute()
    private var version = ""
    private var routed = false
    private var acceptsReports: Bool { target != nil && (!routed || route.acknowledged) }
    private func reportState(_ text: String) { target?.reportState(text) }
    private var codec: OpaquePointer?
    private var heartbeat: DispatchSourceTimer?
    private var connectionReady = false
    private var sessionReady = false
    private var closed = false
    private var closeCompleted = false
    private var closeWaiters: [CheckedContinuation<Void, Never>] = []
    private var lastReceive = DispatchTime.now().uptimeNanoseconds
    private var invalidTabletFrames = 0
    private var attachedGeneration: UInt16?
    // Aggregate transport diagnostics, never report contents or pen coordinates.
    // These fields belong to the codec queue, like the connection itself.
    private var receivedTabletTypes: [UInt16: UInt64] = [:]
    private var returnedHostTypes: [UInt16: UInt64] = [:]
    private var lastTabletReport: UInt64 = 0
    private var lastHostControl: UInt64 = 0
    private var lastFlowLog = DispatchTime.now().uptimeNanoseconds

    init(queue: DispatchQueue, endpoint: NWEndpoint?, label: String, bluetoothIdentifier: UUID?,
         clientPrivateKey: Data, relayPublicKey: Data,
         onUnexpectedClose: @escaping @Sendable (PlankRelayCloseReason) -> Void) throws {
        let bluetooth = bluetoothIdentifier != nil
        guard clientPrivateKey.count == 32, relayPublicKey.count == 32, bluetooth || endpoint != nil else {
            throw PlankRelayLiveError.invalidConfiguration
        }
        let created = clientPrivateKey.withUnsafeBytes { clientBytes in
            relayPublicKey.withUnsafeBytes { relayBytes in
                pltr_client_link_create(
                    clientBytes.bindMemory(to: UInt8.self).baseAddress,
                    relayBytes.bindMemory(to: UInt8.self).baseAddress,
                    bluetooth ? 1 : 2 // Transport is part of the authenticated Noise prologue.
                )
            }
        }
        guard let created else { throw PlankRelayLiveError.invalidConfiguration }
        codec = created
        if let bluetoothIdentifier {
            connection = PlankRelayBluetoothTransport(identifier: bluetoothIdentifier)
        } else if let endpoint {
            connection = PlankRelayTCPTransport(endpoint: endpoint)
        } else {
            pltr_client_link_destroy(created)
            throw PlankRelayLiveError.invalidConfiguration
        }
        self.bluetooth = bluetooth
        self.queue = queue
        self.label = label
        self.onUnexpectedClose = onUnexpectedClose
    }

    func start() {
        queue.async { [self] in
            guard !closed else { return }
            connection.start(queue: queue, ready: { [weak self] in
                guard let self, !self.closed else { return }
                self.connectionReady = true
                self.reportState(self.bluetooth ? "Bluetooth Relay connected; verifying its identity…" : "Relay connected; verifying its identity…")
                self.lastReceive = DispatchTime.now().uptimeNanoseconds
                var bytes = [UInt8](repeating: 0, count: 256)
                var written = 0
                guard let codec = self.codec,
                      pltr_client_link_start(codec, &bytes, bytes.count, &written) == 0 else {
                    self.closeOnQueue(reason: .handshakeStartFailed); return
                }
                self.write(Data(bytes.prefix(written)))
                self.receiveNext()
            }, failed: { [weak self] error in
                guard let self else { return }
                NSLog("PLANK Relay transport failed: %@", String(describing: error))
                self.closeOnQueue(reason: .connectionEnded)
            })
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1))
            timer.setEventHandler { [weak self] in self?.tick() }
            heartbeat = timer
            timer.resume()
        }
    }

    func forwardHostFrame(_ frame: Data, from source: PlankRelaySessionBridge) {
        guard !closed, source === target, acceptsReports, source.wantsTablet else { return }
        let valid = frame.withUnsafeBytes { bytes in
            plank_vision_raw_hid_frame_valid(
                bytes.bindMemory(to: UInt8.self).baseAddress,
                frame.count, PLANK_VISION_RAW_HID_FROM_HOST
            )
        }
        guard valid == 1 else { closeOnQueue(reason: .invalidHostFrame); return }
        guard frame.count >= 12,
              (UInt16(frame[10]) | (UInt16(frame[11]) << 8)) == attachedGeneration else { return }
        let type = UInt16(frame[6]) | (UInt16(frame[7]) << 8)
        returnedHostTypes[type, default: 0] &+= 1
        lastHostControl = DispatchTime.now().uptimeNanoseconds
        if frame.count >= 24, frame[6] == 10 {
            let generation = UInt16(frame[10]) | (UInt16(frame[11]) << 8)
            let result = frame[20..<24].contains { $0 != 0 }
            if result && attachedGeneration == generation {
                attachedGeneration = nil
            }
        }
        send(Message.hostFrame, frame)
    }

    // Called on the same serial queue as accept(). Any older reports arriving
    // between a switch and its acknowledgement belong to the previous Host.
    func select(_ next: PlankRelaySessionBridge?) {
        guard !closed else { return }
        retire()
        target = next
        if sessionReady { routeTarget() }
    }

    private func retire() {
        if let previous = target {
            if let generation = attachedGeneration {
                var suspend = [UInt8](repeating: 0, count: 20)
                if plank_vision_raw_hid_make_suspend(generation, &suspend, suspend.count) == 1 {
                    previous.inputQueue.append(.rawHid(Data(suspend)))
                }
            }
            previous.releaseDevices()
            previous.preflight.beginRelayConnection()
        }
        attachedGeneration = nil
        target = nil
    }

    private func routeTarget() {
        if routed {
            guard let payload = route.select(target?.devices ?? 0) else {
                closeOnQueue(reason: .invalidStatus)
                return
            }
            send(Message.route, payload)
        } else {
            // Older drawing servers only understand a single tablet owner.
            guard let target, target.wantsTablet, route.id == 0 else {
                target?.reportUSB("Update the Linux relay to use USB devices.")
                closeOnQueue(reason: .sessionReplaced)
                return
            }
            _ = route.select(1)
            if target.usbMask != 0 { target.reportUSB("Update the Linux relay for keyboard and mouse.") }
            var payload = Data(repeating: 0, count: 5)
            for i in 0..<4 { payload[i] = UInt8(truncatingIfNeeded: target.features >> (i * 8)) }
            payload[4] = 1
            send(Message.sessionReady, payload)
            ready()
        }
    }

    private func ready() {
        guard let target else { return }
        target.preflight.relayAuthenticated(version: version)
        target.reportLink(.authenticatedRoute(label))
        target.reportLink(.ready)
        target.updateUSBStatus()
    }

    func close(reason: PlankRelayCloseReason) {
        queue.async { [self] in closeOnQueue(reason: reason, sendEnd: true) }
    }

    func waitForClose() async {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                if closeCompleted { continuation.resume() }
                else { closeWaiters.append(continuation) }
            }
        }
    }

    private func tick() {
        guard !closed else { return }
        let nowNanos = DispatchTime.now().uptimeNanoseconds
        let elapsed = nowNanos - lastReceive
        if sessionReady && nowNanos - lastFlowLog >= 5_000_000_000 {
            func counts(_ values: [UInt16: UInt64]) -> String {
                values.keys.sorted().map { "\($0):\(values[$0]!)" }.joined(separator: ",")
            }
            func age(_ time: UInt64) -> String {
                time == 0 ? "none" : String(format: "%.0fms", Double(nowNanos - time) / 1_000_000)
            }
            NSLog("PLANK Relay flow: transport=%@ generation=%@ active=%d ready=%d receivedTypes=[%@] lastReport=%@ hostTypes=[%@] lastHostControl=%@",
                  bluetooth ? "Bluetooth" : "TCP", attachedGeneration.map(String.init) ?? "none",
                  target == nil ? 0 : 1, target?.preflight.snapshot.ready == true ? 1 : 0,
                  counts(receivedTabletTypes), age(lastTabletReport), counts(returnedHostTypes), age(lastHostControl))
            lastFlowLog = nowNanos
        }
        // A service name on another subnet can remain unresolved without ever
        // reaching the Relay. Move to the pinned address promptly in that case.
        let timeoutSeconds = sessionReady ? 3 : (connectionReady ? 10 : (bluetooth ? PlankRelayConnectionTiming.bluetoothLinkDeadlineSeconds : 4))
        guard elapsed < UInt64(timeoutSeconds) * 1_000_000_000 else {
            closeOnQueue(reason: .heartbeatTimeout)
            return
        }
        guard connectionReady else { return }
        guard sessionReady else { return }
        var payload = Data(repeating: 0, count: 16)
        let now = DispatchTime.now().uptimeNanoseconds / 1_000
        for index in 0..<8 {
            payload[index] = UInt8(truncatingIfNeeded: now >> (index * 8))
            payload[8 + index] = payload[index]
        }
        send(Message.ping, payload)
    }

    private func receiveNext() {
        guard !closed else { return }
        connection.receive { [weak self] data, complete, error in
            guard let self else { return }
            self.queue.async {
                guard !self.closed else { return }
                if let data, !data.isEmpty {
                    self.lastReceive = DispatchTime.now().uptimeNanoseconds
                    self.accept(data)
                }
                if error != nil { self.closeOnQueue(reason: .receiveError) }
                else if complete { self.closeOnQueue(reason: .relayClosedStream) }
                else { self.receiveNext() }
            }
        }
    }

    private func accept(_ data: Data) {
        guard let codec, !closed else { return }
        var offset = 0
        var response = [UInt8](repeating: 0, count: 256)
        var payload = [UInt8](repeating: 0, count: 8192)
        while offset < data.count && !closed {
            var consumed = 0, responseSize = 0, payloadSize = 0
            var type: UInt16 = 0
            let result = data.withUnsafeBytes { bytes in
                pltr_client_link_receive(
                    codec,
                    bytes.bindMemory(to: UInt8.self).baseAddress?.advanced(by: offset),
                    data.count - offset, &consumed,
                    &response, response.count, &responseSize,
                    &type, &payload, payload.count, &payloadSize
                )
            }
            guard result >= 0, consumed > 0 else { closeOnQueue(reason: .decodeFailed); return }
            offset += consumed
            if responseSize > 0 { write(Data(response.prefix(responseSize))) }
            guard result == 1, type != 0 else { continue }
            let body = Data(payload.prefix(payloadSize))
            switch type {
            case Message.status:
                guard payloadSize >= 8 else { closeOnQueue(reason: .invalidStatus); return }
                if !sessionReady {
                    version = pltr_client_link_peer_version(codec).map { String(cString: $0) } ?? ""
                    routed = pltr_client_link_supports_routing(codec) == 1
                    sessionReady = true
                    routeTarget()
                    continue
                }
                guard acceptsReports, let target, target.wantsTablet else { continue }
                target.preflight.observeRelayStatus(body)
                switch body[0] {
                case 0: reportState("Waiting for the tablet.")
                case 1, 2: reportState("Attaching the Wacom to the Host…")
                case 3: reportState("Wacom tablet attached to the Host.")
                case 4: reportState("Waiting for the tablet to reconnect.")
                default: reportState("The relay could not attach the tablet.")
                }
            case Message.routeAck:
                guard routed, route.acknowledge(body) else { closeOnQueue(reason: .invalidStatus); return }
                if route.acknowledged { ready() }
            case Message.input:
                guard routed, acceptsReports, let target else { continue }
                if !target.receiveUSB(body) { closeOnQueue(reason: .invalidClientFrame); return }
            case Message.clientFrame:
                guard acceptsReports, let target, target.wantsTablet else { continue }
                guard sessionReady, body.count > 8 else { closeOnQueue(reason: .invalidClientFrame); return }
                let frame = Data(body.dropFirst(8))
                let valid = frame.withUnsafeBytes { bytes in
                    plank_vision_raw_hid_frame_valid(
                        bytes.bindMemory(to: UInt8.self).baseAddress,
                        frame.count, PLANK_VISION_RAW_HID_TO_HOST
                    )
                }
                if valid == 1 {
                    let type = UInt16(frame[6]) | (UInt16(frame[7]) << 8)
                    let generation = UInt16(frame[10]) | (UInt16(frame[11]) << 8)
                    receivedTabletTypes[type, default: 0] &+= 1
                    if type == 3 { lastTabletReport = DispatchTime.now().uptimeNanoseconds }
                    if type == 1 {
                        guard generation != 0, target.acceptGeneration(generation) else {
                            closeOnQueue(reason: .generationRejected)
                            return
                        }
                    }
                    guard target.deliverTabletFrame(frame) else {
                        // Preserve the accepted prefix. Suspend the attached
                        // generation, then use the normal fresh Relay handshake.
                        closeOnQueue(reason: .inputBackpressure)
                        return
                    }
                    if type == 1 { attachedGeneration = generation }
                    else if (type == 9 || type == 13), attachedGeneration == generation {
                        attachedGeneration = nil
                    }
                }
                else {
                    invalidTabletFrames += 1
                    if invalidTabletFrames >= 3 { closeOnQueue(reason: .invalidTabletFrames); return }
                }
            case Message.ping:
                guard body.count == 16 else { closeOnQueue(reason: .invalidPing); return }
                var pong = Data(body)
                pong.append(Data(repeating: 0, count: 16))
                let now = DispatchTime.now().uptimeNanoseconds / 1_000
                for i in 0..<8 {
                    let byte = UInt8(truncatingIfNeeded: now >> (i * 8))
                    pong[16 + i] = byte
                    pong[24 + i] = byte
                }
                send(Message.pong, pong)
            case Message.pong:
                guard body.count == 32 else { closeOnQueue(reason: .invalidPong); return }
            case Message.goodbye:
                closeOnQueue(reason: .relayGoodbye)
            default:
                closeOnQueue(reason: .unknownMessage)
            }
        }
    }

    private func send(_ type: UInt16, _ payload: Data) {
        guard !closed, let record = encode(type, payload) else {
            closeOnQueue(reason: .encodeFailed)
            return
        }
        write(record)
    }

    private func encode(_ type: UInt16, _ payload: Data) -> Data? {
        guard let codec else { return nil }
        var output = [UInt8](repeating: 0, count: 2 + 8192 + 16 + 16)
        var written = 0
        let result = payload.withUnsafeBytes { bytes in
            pltr_client_link_send(codec, type,
                                  bytes.bindMemory(to: UInt8.self).baseAddress,
                                  payload.count, &output, output.count, &written)
        }
        return result == 0 ? Data(output.prefix(written)) : nil
    }

    private func write(_ data: Data) {
        connection.send(data) { [weak self] error in
            guard let self, error != nil else { return }
            self.queue.async { self.closeOnQueue(reason: .writeFailed) }
        }
    }

    private func closeOnQueue(reason: PlankRelayCloseReason, sendEnd: Bool = false) {
        guard !closed else { return }
        // One line per link, recorded before teardown changes the state.
        NSLog("PLANK Relay link closed: reason=%@ sessionReady=%d active=%d attached=%d sinceReceive=%.0fms",
              reason.rawValue, sessionReady ? 1 : 0, target == nil ? 0 : 1,
              attachedGeneration == nil ? 0 : 1,
              Double(DispatchTime.now().uptimeNanoseconds - lastReceive) / 1_000_000)
        retire()
        var finalRecord: Data?
        if sendEnd && sessionReady {
            if !routed, let suspend = encode(Message.sessionActive, Data([0])) {
                write(suspend)
            }
            finalRecord = encode(Message.sessionEnd, Data([1]))
        }
        closed = true
        heartbeat?.cancel()
        heartbeat = nil
        if let codec { pltr_client_link_destroy(codec) }
        codec = nil
        if let finalRecord {
            connection.send(finalRecord) { [self] _ in
                queue.async { self.completeClose() }
            }
            queue.asyncAfter(deadline: .now() + .seconds(1)) { [self] in
                completeClose()
            }
        } else {
            completeClose()
        }
        if !sendEnd { onUnexpectedClose(reason) }
    }

    private func completeClose() {
        guard !closeCompleted else { return }
        closeCompleted = true
        connection.cancel()
        let waiters = closeWaiters
        closeWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }
}

/// Why the Client ended a Relay link or made it inactive. Diagnostic only;
/// the Relay wire protocol is unchanged.
enum PlankRelayCloseReason: String, Sendable {
    // Local decisions.
    case focusChange
    case userDisconnect
    case upstreamSessionFailure
    case sessionEnded
    case sessionReplaced
    case continueWithoutTablet
    // Relay link failures.
    case connectionEnded
    case handshakeStartFailed
    case heartbeatTimeout
    case receiveError
    case relayClosedStream
    case decodeFailed
    case invalidStatus
    case invalidClientFrame
    case generationRejected
    case invalidTabletFrames
    case invalidPing
    case invalidPong
    case relayGoodbye
    case unknownMessage
    case encodeFailed
    case writeFailed
    case invalidHostFrame
    case inputBackpressure
}

enum PlankRelayLiveError: Error {
    case invalidConfiguration
}
