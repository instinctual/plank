import Foundation
import CoreVideo

enum PlankHostFeature {
    static let normalizedPen: UInt32 = 0x01
    static let rawHidTablet: UInt32 = 0x04
    static let rawHidFocusSuspend: UInt32 = 0x20
    static let tabletRelayRequired = rawHidTablet | rawHidFocusSuspend
}

// The Rust endpoint synchronizes its input and video queues independently.
// Keep it alive until the input sender has exited before destroying it.
private final class PlankTransportHandle: @unchecked Sendable {
    let pointer: OpaquePointer

    init(_ pointer: OpaquePointer) {
        self.pointer = pointer
    }
}

private final class PlankInputSenderState: @unchecked Sendable {
    struct DiagnosticSnapshot {
        let acceptedEvents: UInt64, submittedPackets: UInt64, packetCountExact: Bool
        let normalizedPenSubmits: UInt64, rawHidSubmits: UInt64
        let maxSubmitNanos: UInt64, failedSubmitNanos: UInt64
        let batchOutstanding: UInt64, batchAgeNanos: UInt64, maxBatchNanos: UInt64
    }
    private let lock = NSLock()
    private var failed = false
    private var accepted: UInt64 = 0
    private var maxSendNanos: UInt64 = 0
    private var failedSendNanos: UInt64 = 0
    private var tabletReportsAccepted: UInt64 = 0
    private var tabletMessagesAccepted: UInt64 = 0
    private var lastTabletReportSend: UInt64 = 0
    // Diagnostic-only accounting. The C raw-HID bridge may synthesize reset
    // packets, so event-vs-QUIC subtraction is exact only without that source.
    private var submittedPackets: UInt64 = 0, normalizedPenSubmits: UInt64 = 0, rawHidSubmits: UInt64 = 0
    private var packetCountExact = true
    private var batchOutstanding: UInt64 = 0, batchStartedAt: UInt64 = 0, maxBatchNanos: UInt64 = 0
    private static func adding(_ a: UInt64, _ b: UInt64) -> UInt64 {
        let (value, overflow) = a.addingReportingOverflow(b)
        return overflow ? UInt64.max : value
    }
    static func packetCount(for event: PlankInputEvent) -> UInt64? {
        switch event {
        case .rawHid: return nil
        case let .scroll(vertical, horizontal):
            return UInt64((vertical == 0 ? 0 : 1) + (horizontal == 0 ? 0 : 1))
        default: return 1
        }
    }
    static func isNormalizedPen(_ event: PlankInputEvent) -> Bool {
        if case .pen = event { return true }; return false
    }

    func markFailed() {
        lock.lock()
        failed = true
        lock.unlock()
    }

    func recordBatchStarted(count: Int, at: UInt64) {
        lock.lock(); defer { lock.unlock() }
        batchOutstanding = UInt64(max(0, count)); batchStartedAt = at
    }
    func recordBatchFinished(at: UInt64) {
        lock.lock(); defer { lock.unlock() }
        if batchStartedAt != 0, at >= batchStartedAt { maxBatchNanos = max(maxBatchNanos, at - batchStartedAt) }
        batchOutstanding = 0; batchStartedAt = 0
    }
    func recordSend(nanos: UInt64, succeeded: Bool, tabletType: UInt16? = nil,
                    normalizedPen: Bool = false, packetCount: UInt64? = 1) {
        lock.lock()
        maxSendNanos = max(maxSendNanos, nanos)
        if succeeded { accepted &+= 1 } else { failedSendNanos = nanos }
        if batchOutstanding > 0 { batchOutstanding -= 1 }
        if succeeded {
            if normalizedPen { normalizedPenSubmits = Self.adding(normalizedPenSubmits, 1) }
            if let packetCount { submittedPackets = Self.adding(submittedPackets, packetCount) }
            else {
                rawHidSubmits = Self.adding(rawHidSubmits, 1)
                // At least one raw packet was accepted, possibly with a reset.
                submittedPackets = Self.adding(submittedPackets, 1); packetCountExact = false
            }
        } else {
            // A two-axis scroll or initial raw-HID reset can partially submit
            // before an error; no exact native backlog claim is made afterward.
            packetCountExact = false
        }
        if succeeded, let tabletType {
            tabletMessagesAccepted &+= 1
            if tabletType == 3 {
                tabletReportsAccepted &+= 1
                lastTabletReportSend = DispatchTime.now().uptimeNanoseconds
            }
        }
        lock.unlock()
    }

    func diagnosticSnapshot(at: UInt64) -> DiagnosticSnapshot {
        lock.lock(); defer { lock.unlock() }
        return DiagnosticSnapshot(acceptedEvents: accepted, submittedPackets: submittedPackets,
            packetCountExact: packetCountExact, normalizedPenSubmits: normalizedPenSubmits, rawHidSubmits: rawHidSubmits,
            maxSubmitNanos: maxSendNanos, failedSubmitNanos: failedSendNanos, batchOutstanding: batchOutstanding,
            batchAgeNanos: batchStartedAt != 0 && at >= batchStartedAt ? at - batchStartedAt : 0,
            maxBatchNanos: maxBatchNanos)
    }

    var tabletSummary: (reports: UInt64, messages: UInt64, lastReport: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        return (tabletReportsAccepted, tabletMessagesAccepted, lastTabletReportSend)
    }

    /// Events the native endpoint accepted, slowest submission, and the
    /// duration of the failed submission (0 when none failed).
    var sendSummary: (accepted: UInt64, maxNanos: UInt64, failedNanos: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        return (accepted, maxSendNanos, failedSendNanos)
    }

    var hasFailed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return failed
    }
}

enum PlankSessionError: LocalizedError, Sendable {
    case transport(String)
    case lostTransport
    case desktopHandoff
    case sessionTakenOver
    case invalidNegotiation
    case noVideo

    var errorDescription: String? {
        switch self {
        case let .transport(message): return message
        case .lostTransport: return "The connection to your workstation was lost. Reconnect to continue."
        case .desktopHandoff: return "Sign in to PLANK again to open your Linux desktop."
        case .sessionTakenOver: return "This PLANK session was transferred to another Client."
        case .invalidNegotiation: return "The Host returned invalid native session values."
        case .noVideo: return "The Host started the session but sent no video frame."
        }
    }
}

// Shape chunks arrive on the same reliable data channel as cursor positions.
// Only a complete, ordered generation becomes visible to the presentation layer.
private struct CursorShapeAssembly {
    private var pixels = Data()
    private var generation: UInt64 = 0
    private var width = 0
    private var height = 0
    private var hotspotX = 0
    private var hotspotY = 0
    private var visible = false

    mutating func append(
        event: PlankVisionCursorEvent,
        chunk: ArraySlice<UInt8>
    ) -> PlankRemoteCursorShape? {
        let first = event.flags & UInt32(PLANK_VISION_CURSOR_FIRST_CHUNK) != 0
        let last = event.flags & UInt32(PLANK_VISION_CURSOR_LAST_CHUNK) != 0
        let currentVisibility = event.flags & UInt32(PLANK_VISION_CURSOR_VISIBLE) != 0
        if first {
            guard event.chunk_offset == 0 else { return nil }
            pixels = Data()
            pixels.reserveCapacity(Int(event.image_size))
            generation = event.generation
            width = Int(event.width)
            height = Int(event.height)
            hotspotX = Int(event.hotspot_x)
            hotspotY = Int(event.hotspot_y)
            visible = currentVisibility
        }
        guard !pixels.isEmpty || first,
              generation == event.generation,
              width == event.width,
              height == event.height,
              hotspotX == event.hotspot_x,
              hotspotY == event.hotspot_y,
              visible == currentVisibility,
              pixels.count == event.chunk_offset else {
            pixels = Data()
            return nil
        }
        pixels.append(contentsOf: chunk)
        guard last else { return nil }
        guard pixels.count == event.image_size else {
            pixels = Data()
            return nil
        }
        let shape = PlankRemoteCursorShape(
            pixels: pixels,
            width: width,
            height: height,
            hotspotX: hotspotX,
            hotspotY: hotspotY,
            visible: visible,
            generation: generation
        )
        pixels = Data()
        return shape
    }
}


private final class PlankControlBuffer: @unchecked Sendable {
    private(set) var close = PlankControlClose()
    private var chunk = [UInt8](repeating: 0, count: Int(PLANK_VISION_CURSOR_MAX_CHUNK_SIZE))
    private var assembly = CursorShapeAssembly()

    func receive(from transport: OpaquePointer,
                 liveBitrate: PlankLiveBitrate?,
                 onCursor: @Sendable (PlankCursorUpdate) -> Void,
                 onRawHid: @Sendable (Data) -> Void) -> PlankControlReceiver.Result {
        // Live bitrate requests leave from this thread, which runs at least
        // every 20 ms and is joined before the endpoint is destroyed.
        if let liveBitrate, !liveBitrate.pump(send: {
            plank_vision_transport_set_video_bitrate(transport, $0) == PLANK_VISION_TRANSPORT_OK
        }) {
            return .failed("The live bitrate request could not be sent" +
                           PlankSessionEngine.failureSuffix(transport))
        }
        var event = PlankVisionCursorEvent()
        var size = 0
        let result = plank_vision_transport_receive_data_event(
            transport, &event, &chunk, chunk.count, &size, 20
        )
        if result == PLANK_VISION_TRANSPORT_TIMEOUT { return .idle }
        if result == PLANK_VISION_TRANSPORT_DATA_IGNORED { return .packet(.ignored) }
        guard result == PLANK_VISION_TRANSPORT_OK else {
            return .failed("The remote control channel stopped unexpectedly" +
                           PlankSessionEngine.failureSuffix(transport))
        }
        switch event.type {
        case UInt16(PLANK_VISION_DESKTOP_HANDOFF):
            close.announcedDesktop(at: .now)
            return .packet(.ignored)
        case UInt16(PLANK_VISION_HOST_CLOSED), UInt16(PLANK_VISION_SESSION_TAKEN_OVER):
            close.hostClosed(takenOver: event.type == UInt16(PLANK_VISION_SESSION_TAKEN_OVER))
            return .failed("The Host closed this session.")
        case UInt16(PLANK_VISION_CURSOR_POSITION):
            onCursor(.position(PlankRemoteCursor(
                x: Int(event.x), y: Int(event.y),
                frameWidth: Int(event.frame_width), frameHeight: Int(event.frame_height),
                sequence: event.sequence
            )))
            return .packet(.position)
        case UInt16(PLANK_VISION_CURSOR_SHAPE):
            if let shape = assembly.append(event: event, chunk: chunk.prefix(size)) {
                onCursor(.shape(shape))
            }
            return .packet(.shape)
        case UInt16(PLANK_VISION_RAW_HID_EVENT):
            onRawHid(Data(chunk.prefix(size)))
            return .packet(.tablet)
        case UInt16(PLANK_VISION_BITRATE_APPLIED):
            liveBitrate?.acknowledge(requestedKbps: Int(event.bitrate_requested_kbps),
                                     appliedKbps: Int(event.bitrate_applied_kbps))
            NSLog("PLANK live bitrate acknowledged: requested=%u applied=%u peak=%u kbps",
                  event.bitrate_requested_kbps, event.bitrate_applied_kbps,
                  event.bitrate_peak_kbps)
            return .packet(.ignored)
        default: return .packet(.ignored)
        }
    }
}

struct PlankSessionEngine: Sendable {
    func stream(
        host: String,
        topology: PlankTopology,
        frameRate: Int,
        encoderTargetKbps: Int,
        launch: PlankLaunchCredentials,
        inputQueue: PlankInputQueue,
        sessionLabel: String = "-",
        relayState: @escaping @Sendable () -> String = { "not applicable" },
        onAudioHealth: @escaping @Sendable (String?) -> Void,
        onAudioProgress: (@Sendable (String) -> Void)?,
        shouldReportProgress: @escaping @Sendable () -> Bool,
        liveBitrate: PlankLiveBitrate? = nil,
        beforeTransportClose: @escaping @Sendable () -> Void = {},
        onFrame: @escaping @Sendable (PlankRenderedFrame) -> Void,
        onVideoProgress: @escaping @Sendable (PlankToolbarReadings) -> Void,
        onCursor: @escaping @Sendable (PlankCursorUpdate) -> Void,
        onHostFeatures: @escaping @Sendable (UInt32) -> Void,
        onRawHid: @escaping @Sendable (Data) -> Void,
        onTabletFrameSent: @escaping @Sendable (Data) -> Void
    ) async throws {
        let sessionStart = DispatchTime.now().uptimeNanoseconds
        let timing = PlankTimingCapture.shared
        timing.beginSession(sessionLabel)
        let controlLifetime = PlankControlReceiverLifetime()
        let worker = Task.detached(priority: .userInitiated) {
            var error = [CChar](repeating: 0, count: 512)
            let transport = host.withCString { hostPointer in
                launch.certificateSHA256.withCString { certificatePointer in
                    launch.transportToken.withCString { tokenPointer in
                        plank_vision_transport_connect(
                            hostPointer,
                            launch.transportPort,
                            certificatePointer,
                            tokenPointer,
                            launch.udpPayloadMTU,
                            !launch.macDesktop && topology.supportsDesktopHandoff ? 1 : 0,
                            { Task.isCancelled ? 1 : 0 },
                            &error,
                            error.count
                        )
                    }
                }
            }
            guard let transport else {
                try Task.checkCancellation()
                throw PlankSessionError.transport(Self.nativeMessage(error))
            }
            defer { beforeTransportClose(); plank_vision_transport_disconnect(transport) }

            let (audioFormat, hostFeatures) = try Self.mediaSettings(transport, launch: launch,
                topology: topology, frameRate: frameRate, encoderTargetKbps: encoderTargetKbps,
                sessionLabel: sessionLabel)
            // Declared after the transport's defer, so it runs first: the
            // receive thread has exited before the endpoint is destroyed.
            let audio = try PlankAudioReceiver(
                transport: transport, format: audioFormat,
                sessionLabel: sessionLabel, onHealth: onAudioHealth,
                shouldReportProgress: shouldReportProgress, onProgress: onAudioProgress
            )
            defer { audio.stop() }
            audio.start(owner: inputQueue.audioID)
            onHostFeatures(hostFeatures)
            liveBitrate?.setSupported(
                PlankLiveBitrateState.hostSupportsChanges(hostFeatures)
            )
            let rawHidAvailable = hostFeatures & PlankHostFeature.tabletRelayRequired ==
                PlankHostFeature.tabletRelayRequired

            let endpoint = PlankTransportHandle(transport)
            // The data lane cannot depend on frame arrival, decoding, or recovery.
            // Its buffers and shape assembler belong solely to this receive thread.
            let controlBuffer = PlankControlBuffer()
            let controls = PlankControlReceiver {
                controlBuffer.receive(from: endpoint.pointer, liveBitrate: liveBitrate,
                                      onCursor: onCursor, onRawHid: onRawHid)
            }
            controlLifetime.install(controls)
            controls.start()
            defer { controls.stop() } // Join before endpoint destruction on every exit.

            let profile = launch.video.profile
            func makeDecoder() -> PlankHardwareVideoDecoder {
                PlankHardwareVideoDecoder(h264: profile == .h264, pixelFormat: profile.pixelFormat)
            }
            var decoder = makeDecoder()
            var payload = [UInt8](repeating: 0, count: 4 * 1024 * 1024)
            var frame = PlankVisionVideoFrame()
            var receivedFrames: UInt64 = 0
            var decodedFrames: UInt64 = 0
            var lastReceivedFrameNumber: UInt64?
            var decodeNanos: UInt64 = 0
            var decodeCalls: UInt64 = 0
            var lastVideoReport = DispatchTime.now().uptimeNanoseconds
            let meter = plank_vision_meter_create(lastVideoReport, timing.renderedCount)
            defer { plank_vision_meter_destroy(meter) }
            var keyFrames: UInt64 = 0
            var frameGaps: UInt64 = 0
            var lastDecodedFrameTime = lastVideoReport
            var lastFrameTime = UInt64(0)
            var recovery = PlankVideoDecoderRecovery()
            let senderState = PlankInputSenderState()
            var lastTabletFlowLog = sessionStart
            var lastInputFlowLog = sessionStart
            let sender = Task.detached(priority: .userInitiated) {
                for await _ in inputQueue.signals {
                    let batch = inputQueue.drain()
                    senderState.recordBatchStarted(count: batch.count, at: DispatchTime.now().uptimeNanoseconds)
                    defer { senderState.recordBatchFinished(at: DispatchTime.now().uptimeNanoseconds) }
                    for event in batch {
                        guard !inputQueue.isStopped else { return }
                        let sendStart = DispatchTime.now().uptimeNanoseconds
                        let sent = Self.send(
                            event, to: endpoint.pointer,
                            rawHidAvailable: rawHidAvailable,
                            penAvailable: hostFeatures & PlankHostFeature.normalizedPen != 0
                        ) == PLANK_VISION_TRANSPORT_OK
                        senderState.recordSend(
                            nanos: DispatchTime.now().uptimeNanoseconds - sendStart,
                            succeeded: sent,
                            tabletType: {
                                guard case let .rawHid(frame) = event, frame.count >= 8 else { return nil }
                                return UInt16(frame[6]) | (UInt16(frame[7]) << 8)
                            }(),
                            normalizedPen: PlankInputSenderState.isNormalizedPen(event),
                            packetCount: PlankInputSenderState.packetCount(for: event)
                        )
                        guard sent else {
                            senderState.markFailed()
                            inputQueue.stop()
                            return
                        }
                        if case let .rawHid(frame) = event {
                            onTabletFrameSent(frame)
                        }
                    }
                }
            }
            do {
                while !Task.isCancelled {
                    if let failure = controls.snapshot.failure {
                        throw PlankSessionError.transport(failure)
                    }
                    if inputQueue.overloaded {
                        throw PlankSessionError.transport("Input could not keep up. Reconnect to reset the remote input state.")
                    }
                    if senderState.hasFailed {
                        throw PlankSessionError.transport(
                            "The remote input channel stopped unexpectedly" + Self.failureSuffix(transport)
                        )
                    }
                    if inputQueue.takePictureRequest() {
                        try Self.requestPicture(transport)
                    }
                    var payloadSize = 0
                    let result = plank_vision_transport_receive_video(
                        transport, &frame, &payload,
                        payload.count, &payloadSize, 30
                    )
                    let reportTime = DispatchTime.now().uptimeNanoseconds
                    if reportTime >= lastInputFlowLog, reportTime - lastInputFlowLog >= 2_000_000_000 {
                        let queued = inputQueue.diagnostics
                        let sender = senderState.diagnosticSnapshot(at: reportTime)
                        var stats = PlankVisionVideoStats()
                        _ = plank_vision_transport_video_stats(transport, &stats)
                        func ms(_ nanos: UInt64) -> Double { Double(nanos) / 1_000_000 }
                        // submittedPackets is exact only when packetCountExact
                        // holds. nativeQUICHanded is not wire/Host receipt; the
                        // Swift queue excludes this drained, outstanding batch.
                        NSLog("PLANK input flow diagnostics: session=%@ submittedEvents=%llu submittedPackets=%llu packetCountExact=%d normalizedPens=%llu rawHidEvents=%llu nativeQUICHanded=%llu maxSubmit=%.2fms failedSubmit=%.2fms batchOutstanding=%llu batchAge=%.2fms maxBatch=%.2fms queueDepth=%ld queueHighWater=%ld queueOldest=%.2fms queueMaxDrainAge=%.2fms quicRTT=%lluus quicLost=%llu kyprotoDrops=%llu",
                              sessionLabel, sender.acceptedEvents, sender.submittedPackets, sender.packetCountExact ? 1 : 0,
                              sender.normalizedPenSubmits, sender.rawHidSubmits, stats.input_packets_sent,
                              ms(sender.maxSubmitNanos), ms(sender.failedSubmitNanos), sender.batchOutstanding,
                              ms(sender.batchAgeNanos), ms(sender.maxBatchNanos), queued.depth, queued.highWaterDepth,
                              ms(queued.oldestAgeNanos), ms(queued.maxDrainAgeNanos), stats.quic_rtt_us,
                              stats.quic_packets_lost, stats.kyproto_packets_dropped)
                        lastInputFlowLog = reportTime
                    }
                    if reportTime - lastTabletFlowLog >= 5_000_000_000 {
                        let tablet = senderState.tabletSummary
                        let queued = inputQueue.diagnostics
                        var stats = PlankVisionVideoStats()
                        _ = plank_vision_transport_video_stats(transport, &stats)
                        let age = tablet.lastReport == 0 ? "none" : String(format: "%.0fms", Double(max(reportTime, tablet.lastReport) - tablet.lastReport) / 1_000_000)
                        NSLog("PLANK tablet submission: session=%@ reportsAccepted=%llu messagesAccepted=%llu lastReport=%@ queueDepth=%ld queueAge=%.0fms nativeInputSent=%llu relay=[%@]",
                              sessionLabel, tablet.reports, tablet.messages, age, queued.depth,
                              Double(queued.oldestAgeNanos) / 1_000_000, stats.input_packets_sent, relayState())
                        lastTabletFlowLog = reportTime
                    }
                    if reportTime - lastVideoReport >= 1_000_000_000 {
                        timing.roll(at: reportTime)
                        if shouldReportProgress() {
                            var stats = PlankVisionVideoStats()
                            let decodeMilliseconds = decodeCalls == 0 ? nil :
                                Double(decodeNanos) / Double(decodeCalls) / 1_000_000
                            var progress = PlankToolbarReadings(
                                decodeMilliseconds: decodeMilliseconds,
                                receivedFrames: receivedFrames,
                                decodedFrames: decodedFrames
                            )
                            if plank_vision_transport_video_stats(transport, &stats) == PLANK_VISION_TRANSPORT_OK {
                                progress.droppedFrames = stats.receive_drops
                                let rates = plank_vision_meter_sample(meter, reportTime, stats.video_bytes_received,
                                    decodedFrames, timing.renderedCount, stats.fec_source_symbols,
                                    stats.fec_symbols_missing, stats.fec_symbols_unrecovered)
                                if rates.rendered_fps >= 0 { progress.fps = rates.rendered_fps }
                                if rates.mbps >= 0 { progress.videoMbps = rates.mbps }
                                if rates.decoded_fps >= 0 { progress.decodedFPS = rates.decoded_fps }
                                if rates.loss_before >= 0 { progress.lossBefore = rates.loss_before }
                                if rates.loss_after >= 0 { progress.lossAfter = rates.loss_after }
                                if stats.quic_rtt_us > 0 {
                                    progress.rttMilliseconds = Int((Double(stats.quic_rtt_us) / 1000).rounded())
                                }
                            }
                            progress.keyFrames = keyFrames
                            progress.frameGaps = frameGaps
                            progress.decoder = "VideoToolbox · \(profile.title) · " + (profile.apple ? "BT.709" : "RGB identity")
                            onVideoProgress(progress)
                        }
                        decodeNanos = 0
                        decodeCalls = 0
                        lastVideoReport = reportTime
                    }

                    if result == PLANK_VISION_TRANSPORT_BUFFER_TOO_SMALL,
                       payloadSize > payload.count,
                       payloadSize <= 64 * 1024 * 1024 {
                        payload = [UInt8](repeating: 0, count: payloadSize)
                        continue
                    }
                    if result == PLANK_VISION_TRANSPORT_TIMEOUT {
                        try Task.checkCancellation()
                        if recovery.quietRequestDue(now: reportTime, lastDecoded: lastDecodedFrameTime) {
                            try Self.requestPicture(transport)
                        }
                        continue
                    }
                    if result == PLANK_VISION_TRANSPORT_BUFFER_TOO_SMALL {
                        throw PlankSessionError.transport(
                            "The native video receiver stopped unexpectedly: " +
                            "buffer limit (frame of \(payloadSize) bytes)."
                        )
                    }
                    guard result == PLANK_VISION_TRANSPORT_OK, payloadSize > 0 else {
                        throw PlankSessionError.transport(
                            "The native video receiver stopped unexpectedly" + Self.failureSuffix(transport)
                        )
                    }
                    receivedFrames &+= 1
                    lastFrameTime = reportTime
                    timing.arrival(size: payloadSize)
                    if frame.flags & 1 != 0 { keyFrames &+= 1 }
                    if let lastReceivedFrameNumber,
                       frame.frame_number > lastReceivedFrameNumber + 1 {
                        frameGaps &+= frame.frame_number - lastReceivedFrameNumber - 1
                    }
                    lastReceivedFrameNumber = frame.frame_number

                    // The independent control receiver keeps running throughout
                    // keyframe recovery, frame waits, and synchronous decoding.
                    if !recovery.admit(isKeyFrame: frame.flags & 1 != 0) {
                        if recovery.keyFrameRequestDue(now: reportTime) {
                            try Self.requestPicture(transport)
                        }
                        continue
                    }

                    let decodeStart = DispatchTime.now().uptimeNanoseconds
                    let outcome = payload.withUnsafeBufferPointer { bytes in
                        decoder.decode(UnsafeBufferPointer(rebasing: bytes.prefix(payloadSize)))
                    }
                    let elapsed = DispatchTime.now().uptimeNanoseconds - decodeStart
                    decodeNanos &+= elapsed
                    decodeCalls &+= 1
                    switch outcome {
                    case let .frame(image):
                        decodedFrames &+= 1
                        timing.decoded(nanos: elapsed)
                        lastDecodedFrameTime = reportTime
                        Self.logResumption(recovery.frameDecoded(now: reportTime))
                        onFrame(PlankRenderedFrame(
                            pixelBuffer: image, width: CVPixelBufferGetWidth(image),
                            height: CVPixelBufferGetHeight(image), frameNumber: frame.frame_number,
                            bt709: launch.macDesktop
                        ))
                    case .waiting:
                        recovery.needsOutput()
                        if recovery.quietRequestDue(now: reportTime, lastDecoded: lastDecodedFrameTime) {
                            try Self.requestPicture(transport)
                        }
                    case let .badData(decodeStatus, frameStatus):
                        _ = recovery.badData(now: reportTime)
                        NSLog("PLANK VideoToolbox damaged input %d/%d, requesting a fresh picture",
                              decodeStatus, frameStatus)
                        decoder = makeDecoder()
                        if recovery.keyFrameRequestDue(now: reportTime) {
                            try Self.requestPicture(transport)
                        }
                    case .unavailable:
                        let reason = decoder.lastError ?? "decoder unavailable"
                        guard recovery.hardwareFailed(now: reportTime) == .rebuildHardware else {
                            throw PlankSessionError.transport(
                                "\(profile.title) needs hardware decoding. VideoToolbox could not recover at " +
                                "\(topology.desktopWidth) × \(topology.desktopHeight). \(reason)"
                            )
                        }
                        NSLog("PLANK VideoToolbox rebuilding hardware decoder after %@", reason)
                        decoder = makeDecoder()
                        try Self.requestPicture(transport)
                        recovery.recordKeyFrameRequest(now: reportTime)
                    }
                }
            } catch {
                if !Task.isCancelled {
                    let now = DispatchTime.now().uptimeNanoseconds
                    var stats = PlankVisionVideoStats()
                    _ = plank_vision_transport_video_stats(transport, &stats)
                    NSLog("%@", Self.failureSnapshot(
                        session: sessionLabel,
                        elapsedNanos: now - sessionStart,
                        lastFrameNumber: lastReceivedFrameNumber,
                        lastFrameAgeNanos: lastFrameTime == 0 ? nil : now - lastFrameTime,
                        received: receivedFrames,
                        decoded: decodedFrames,
                        decoder: Self.decoderSummary(recovery),
                        controls: controls.snapshot.summary,
                        queue: inputQueue.diagnostics,
                        sender: senderState.sendSummary,
                        stats: stats,
                        transport: transport,
                        relay: relayState(),
                        error: error
                    ))
                }
                controls.stop()
                let endedAt = ContinuousClock.now
                inputQueue.stop()
                plank_vision_transport_stop_input(transport)
                await sender.value
                var failure = PlankVisionTransportFailure()
                _ = plank_vision_transport_first_failure(transport, &failure, nil, 0)
                let terminated = failure.kind == UInt32(PLANK_VISION_FAILURE_TERMINATED)
                switch controlBuffer.close.reason(transportEnded: terminated, at: endedAt) {
                case .handoff: throw PlankSessionError.desktopHandoff
                case .takenOver: throw PlankSessionError.sessionTakenOver
                case .interrupted: throw PlankSessionError.lostTransport
                case .closed: throw PlankSessionError.transport("The Host ended this session.")
                case nil: throw error
                }
            }
            NSLog("PLANK video summary: session=%@ elapsed=%.1fs decoder=[%@] received=%llu decoded=%llu",
                  sessionLabel,
                  Double(DispatchTime.now().uptimeNanoseconds - sessionStart) / 1_000_000_000,
                  Self.decoderSummary(recovery), receivedFrames, decodedFrames)
            NSLog("PLANK control summary: session=%@ %@", sessionLabel, controls.snapshot.summary)
            controls.stop()
            inputQueue.stop()
            plank_vision_transport_stop_input(transport)
            await sender.value
        }
        try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            controlLifetime.requestStop()
            inputQueue.stop()
            worker.cancel()
        }
    }

    private static func mediaSettings(_ transport: OpaquePointer, launch: PlankLaunchCredentials,
                                      topology: PlankTopology, frameRate: Int, encoderTargetKbps: Int,
                                      sessionLabel: String) throws -> (PlankAudioFormat, UInt32) {
        // The Mac v7 HTTPS reply has already confirmed these exact parameters.
        // Its QUIC control lane carries events immediately, without Linux setup.
        if launch.macDesktop {
            return (PlankAudioFormat(sampleRate: 48_000, channels: 2, streams: 1, coupledStreams: 1,
                                     packetDurationMilliseconds: 5, mapping: [0, 1]),
                    PlankHostFeature.normalizedPen | 0x18)
        }
        var error = [CChar](repeating: 0, count: 512)
        let request = PlankStreamRequest.negotiation(
            topology: topology,
            frameRate: frameRate,
            encoderTargetKbps: encoderTargetKbps, profile: launch.video.profile
        )
        NSLog("PLANK session %@ requesting encoder target %d kbps at %d fps",
              sessionLabel, StreamBitrate.normalized(encoderTargetKbps), frameRate)
        let requestData = try JSONSerialization.data(withJSONObject: request)
        var response = [UInt8](repeating: 0, count: 64 * 1024)
        var responseSize = 0
        let negotiationResult = requestData.withUnsafeBytes { bytes in
            plank_vision_transport_negotiate(
                transport,
                bytes.bindMemory(to: UInt8.self).baseAddress,
                bytes.count,
                &response,
                response.count,
                &responseSize,
                { Task.isCancelled ? 1 : 0 },
                &error,
                error.count
            )
        }
        try Task.checkCancellation()
        guard negotiationResult == PLANK_VISION_TRANSPORT_OK else {
            throw PlankSessionError.transport(Self.nativeMessage(error))
        }
        let responseData = Data(response.prefix(responseSize))
        guard let responseObject = try JSONSerialization.jsonObject(with: responseData) as? [String: Any],
              responseObject["video_format"] as? Int == launch.video.profile.format else {
            throw PlankSessionError.invalidNegotiation
        }
        guard let audioFormat = PlankAudioFormat.negotiated(from: responseObject) else {
            throw PlankSessionError.transport("The Host returned unsupported native audio values.")
        }
        return (audioFormat, UInt32(truncatingIfNeeded: responseObject["host_feature_flags"] as? Int ?? 0))
    }

    private static func requestPicture(_ transport: OpaquePointer) throws {
        try Task.checkCancellation()
        guard plank_vision_transport_request_idr(transport) == PLANK_VISION_TRANSPORT_OK else {
            throw PlankSessionError.transport("Unable to request a fresh video frame.")
        }
    }

    private static func failureKindName(_ kind: UInt32) -> String {
        switch Int(kind) {
        case Int(PLANK_VISION_FAILURE_TERMINATED): return "transport terminated"
        case Int(PLANK_VISION_FAILURE_CANCELLED): return "cancelled"
        case Int(PLANK_VISION_FAILURE_INVALID_PAYLOAD): return "invalid or empty payload"
        case Int(PLANK_VISION_FAILURE_BUFFER_LIMIT): return "buffer limit"
        case Int(PLANK_VISION_FAILURE_QUEUE_FULL): return "native input queue full"
        case Int(PLANK_VISION_FAILURE_INTERNAL): return "internal error"
        default: return "none recorded"
        }
    }

    private static func laneName(_ lane: UInt32) -> String {
        switch Int(lane) {
        case Int(PLANK_VISION_LANE_VIDEO): return "video"
        case Int(PLANK_VISION_LANE_INPUT): return "input"
        case Int(PLANK_VISION_LANE_DATA): return "data"
        case Int(PLANK_VISION_LANE_AUDIO): return "audio"
        default: return "-"
        }
    }

    static func nativeMessage(_ buffer: [CChar]) -> String {
        buffer.withUnsafeBytes { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
    }

    /// The first terminal transport failure and the endpoint's close reason.
    private static func firstFailure(_ transport: OpaquePointer) -> String {
        var failure = PlankVisionTransportFailure()
        var reason = [CChar](repeating: 0, count: 256)
        _ = plank_vision_transport_first_failure(transport, &failure, &reason, reason.count)
        let text = Self.nativeMessage(reason)
        var summary = failureKindName(failure.kind)
        if failure.kind != UInt32(PLANK_VISION_FAILURE_NONE) {
            summary += " lane=\(laneName(failure.lane)) native=\(failure.native_result)" +
                " state=\(failure.endpoint_state)"
        }
        if !text.isEmpty { summary += " reason=\"\(text)\"" }
        return summary
    }

    fileprivate static func failureSuffix(_ transport: OpaquePointer) -> String {
        ": " + firstFailure(transport) + "."
    }

    private static func decoderSummary(_ recovery: PlankVideoDecoderRecovery) -> String {
        "active=VideoToolbox" +
            " badData=\(recovery.badDataRejections) resumed=\(recovery.resumptions)" +
            " hardwareFailures=\(recovery.hardwareFailures)" +
            " awaitingKeyFrame=\(recovery.awaitingKeyFrame)"
    }

    private static func logResumption(_ resumption: PlankVideoDecoderRecovery.Resumption?) {
        guard let resumption else { return }
        NSLog("PLANK video resumed: decoder=VideoToolbox reason=%@ waited=%.0fms discarded=%ld keyframeRequests=%ld",
              resumption.reason.rawValue,
              Double(resumption.waitedNanos) / 1_000_000,
              resumption.discardedFrames, resumption.keyFrameRequests)
    }

    private static func failureSnapshot(
        session: String,
        elapsedNanos: UInt64,
        lastFrameNumber: UInt64?,
        lastFrameAgeNanos: UInt64?,
        received: UInt64,
        decoded: UInt64,
        decoder: String,
        controls: String,
        queue: PlankInputQueueDiagnostics,
        sender: (accepted: UInt64, maxNanos: UInt64, failedNanos: UInt64),
        stats: PlankVisionVideoStats,
        transport: OpaquePointer,
        relay: String,
        error: Error
    ) -> String {
        func ms(_ nanos: UInt64) -> String { String(format: "%.1fms", Double(nanos) / 1_000_000) }
        let frame = lastFrameNumber.map { "#\($0)" } ?? "none"
        let frameAge = lastFrameAgeNanos.map(ms) ?? "-"
        // Accepted counts Client submissions; a two-axis scroll is two native packets.
        let backlog = Int64(bitPattern: sender.accepted &- stats.input_packets_sent)
        return "PLANK session failure: session=\(session)" +
            String(format: " elapsed=%.1fs", Double(elapsedNanos) / 1_000_000_000) +
            " first=[\(firstFailure(transport))]" +
            " video=[last=\(frame) age=\(frameAge) received=\(received) decoded=\(decoded)]" +
            " decoder=[\(decoder)]" +
            " controls=[\(controls)]" +
            " inputQueue=[depth=\(queue.depth) oldest=\(ms(queue.oldestAgeNanos))" +
            " highWater=\(queue.highWaterDepth) maxDrainAge=\(ms(queue.maxDrainAgeNanos))]" +
            " send=[accepted=\(sender.accepted) nativeSent=\(stats.input_packets_sent)" +
            " nativeBacklog=\(backlog) maxSubmit=\(ms(sender.maxNanos))" +
            " failedSubmit=\(sender.failedNanos == 0 ? "none" : ms(sender.failedNanos))]" +
            " quic=[rtt=\(stats.quic_rtt_us)us lost=\(stats.quic_packets_lost)" +
            " kyprotoDrops=\(stats.kyproto_packets_dropped)]" +
            " relay=[\(relay)]" +
            " error=\"\(error.localizedDescription)\""
    }

    private static func send(
        _ input: PlankInputEvent,
        to transport: OpaquePointer,
        rawHidAvailable: Bool,
        penAvailable: Bool
    ) -> Int32 {
        switch input {
        case let .pointer(x, y, maximumX, maximumY):
            return plank_vision_transport_send_mouse_position(
                transport, x, y, maximumX, maximumY
            )
        case let .button(number, pressed):
            return plank_vision_transport_send_mouse_button(
                transport, number, pressed ? 1 : 0
            )
        case let .scroll(vertical, horizontal):
            let verticalResult = vertical == 0 ? Int32(PLANK_VISION_TRANSPORT_OK) :
                plank_vision_transport_send_scroll(transport, vertical, 0)
            guard verticalResult == PLANK_VISION_TRANSPORT_OK else { return verticalResult }
            return horizontal == 0 ? Int32(PLANK_VISION_TRANSPORT_OK) :
                plank_vision_transport_send_scroll(transport, horizontal, 1)
        case let .key(code, pressed, modifiers):
            return plank_vision_transport_send_key(
                transport, code, pressed ? 1 : 0, modifiers
            )
        case let .text(data):
            return data.withUnsafeBytes { bytes in
                plank_vision_transport_send_utf8(
                    transport,
                    bytes.bindMemory(to: UInt8.self).baseAddress,
                    bytes.count
                )
            }
        case let .pen(pen):
            guard penAvailable else { return Int32(PLANK_VISION_TRANSPORT_ERROR) }
            return plank_vision_transport_send_pen(
                transport, pen.phase.rawValue, pen.x, pen.y,
                pen.pressureOrDistance, pen.tilt, pen.rotation
            )
        case let .rawHid(frame):
            guard rawHidAvailable else { return Int32(PLANK_VISION_TRANSPORT_ERROR) }
            return frame.withUnsafeBytes { bytes in
                plank_vision_transport_send_raw_hid(
                    transport,
                    bytes.bindMemory(to: UInt8.self).baseAddress,
                    bytes.count
                )
            }
        }
    }
}
