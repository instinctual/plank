import Foundation

/// Owns one session's playback queue. The render block retains it, so the
/// queue outlives any callback that can still read from it.
final class PlankAudioRingHandle: @unchecked Sendable {
    let pointer: OpaquePointer

    init?() {
        var config = plank_audio_ring_default_config()
        guard let pointer = plank_audio_ring_create(&config) else { return nil }
        self.pointer = pointer
    }

    deinit { plank_audio_ring_destroy(pointer) }

    var stats: PlankAudioRingStats {
        var stats = PlankAudioRingStats()
        plank_audio_ring_stats(pointer, &stats)
        return stats
    }
}

struct PlankAudioOutputStatus: Sendable {
    let outputLatencySeconds: Double
    let ioBufferSeconds: Double
    let error: String?
    let route: String
    let systemVolume: Float
    let mixerVolume: Float
}

/// Receives, decodes and queues Host audio on its own thread, independent of
/// the video receiver and input sender. The transport stays valid until
/// `stop()` returns, which the session engine calls before disconnecting.
final class PlankAudioReceiver: @unchecked Sendable {
    private static let maximumPacketSize = 64 * 1024
    // Never conceal more than 100 ms for one hole; the queue is bounded anyway.
    private static let maximumConcealedSamples: UInt32 = 4_800

    private let transport: OpaquePointer
    private let decoder: OpaquePointer
    private let ring: PlankAudioRingHandle
    private let output: PlankAudioOutput
    private let sessionLabel: String
    private var health = PlankAudioHealth()
    private let onHealth: @Sendable (String?) -> Void
    private let shouldReportProgress: @Sendable () -> Bool
    private let onProgress: (@Sendable (String) -> Void)?
    private let lock = NSLock()
    private let finished = DispatchSemaphore(value: 0)
    private var stopping = false
    private var started = false

    // Receive-thread counters.
    private var packets: UInt64 = 0
    private var holes: UInt64 = 0
    private var concealedFrames: UInt64 = 0
    private var decodeErrors: UInt64 = 0
    private var windowLevel = PlankAudioLevelMeter()
    private var sessionLevel = PlankAudioLevelMeter()

    init(
        transport: OpaquePointer,
        format: PlankAudioFormat,
        sessionLabel: String,
        output: PlankAudioOutput = .shared,
        onHealth: @escaping @Sendable (String?) -> Void,
        shouldReportProgress: @escaping @Sendable () -> Bool,
        onProgress: (@Sendable (String) -> Void)?
    ) throws {
        var error = [CChar](repeating: 0, count: 256)
        let decoder = format.mapping.withUnsafeBufferPointer { mapping in
            plank_audio_decoder_create(
                Int32(format.sampleRate), Int32(format.channels),
                Int32(format.streams), Int32(format.coupledStreams),
                mapping.baseAddress, mapping.count, &error, error.count
            )
        }
        guard let decoder else {
            throw PlankSessionError.transport(PlankSessionEngine.nativeMessage(error))
        }
        guard let ring = PlankAudioRingHandle() else {
            plank_audio_decoder_destroy(decoder)
            throw PlankSessionError.transport("Unable to allocate the audio playback queue.")
        }
        self.transport = transport
        self.decoder = decoder
        self.ring = ring
        self.output = output
        self.sessionLabel = sessionLabel
        self.shouldReportProgress = shouldReportProgress
        self.onProgress = onProgress
        self.onHealth = onHealth
    }

    deinit { plank_audio_decoder_destroy(decoder) }

    func start(owner: UUID) {
        lock.lock()
        guard !started, !stopping else {
            lock.unlock()
            return
        }
        started = true
        lock.unlock()
        output.begin(ring, owner: owner)
        let thread = Thread { [self] in
            run()
            finished.signal()
        }
        thread.name = "PLANK audio receive"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Joins the receive thread, then stops and flushes playback.
    func stop() {
        lock.lock()
        let wasStarted = started
        let alreadyStopping = stopping
        stopping = true
        lock.unlock()
        guard !alreadyStopping else { return }
        if wasStarted {
            finished.wait()
            sessionLevel.merge(windowLevel)
            NSLog("PLANK session %@ audio ended: %@ (decode errors %llu)", sessionLabel,
                  summary(level: sessionLevel.level, status: output.status), decodeErrors)
        }
        output.end(ring)
    }

    private var isStopping: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopping
    }

    private func run() {
        var payload = [UInt8](repeating: 0, count: Self.maximumPacketSize)
        var pcm = [Float](repeating: 0, count: Int(PLANK_VISION_AUDIO_MAX_FRAME_SAMPLES) * 2)
        var lastReport = DispatchTime.now().uptimeNanoseconds
        while !isStopping {
            var packet = PlankVisionAudioPacket()
            var payloadSize = 0
            let result = plank_vision_transport_receive_audio(
                transport, &packet, &payload, payload.count, &payloadSize, 20
            )
            let now = DispatchTime.now().uptimeNanoseconds
            if now - lastReport >= 1_000_000_000 {
                // Health warnings stay active even without an open statistics overlay.
                let error: String?
                if let onProgress, shouldReportProgress() {
                    let status = output.status
                    error = status.error
                    onProgress(summary(level: windowLevel.level, status: status))
                } else {
                    error = output.playbackError
                }
                if health.update(outputError: error, receiverStopped: false, endingSession: isStopping) {
                    onHealth(health.message)
                }
                sessionLevel.merge(windowLevel)
                windowLevel = PlankAudioLevelMeter()
                lastReport = now
            }
            if result == PLANK_VISION_TRANSPORT_TIMEOUT { continue }
            guard result == PLANK_VISION_TRANSPORT_OK else {
                var failure = PlankVisionTransportFailure()
                var reason = [CChar](repeating: 0, count: 256)
                _ = plank_vision_transport_first_failure(transport, &failure, &reason, reason.count)
                let closing = isStopping || failure.kind == UInt32(PLANK_VISION_FAILURE_CANCELLED)
                    || failure.kind == UInt32(PLANK_VISION_FAILURE_TERMINATED)
                if health.update(outputError: nil, receiverStopped: true, endingSession: closing) {
                    plank_audio_ring_request_flush(ring.pointer)
                    onHealth(health.message)
                    NSLog("PLANK session %@ audio receive stopped (%d)", sessionLabel, result)
                }
                return
            }
            if packet.missing_samples != 0 {
                holes &+= 1
                // A hole before the Host's codec header has no frame size;
                // the desktop Client rejects it the same way.
                let frames = plank_audio_concealment_frames(
                    packet.missing_samples, UInt32(packet.frame_samples),
                    Self.maximumConcealedSamples / max(UInt32(packet.frame_samples), 1)
                )
                for _ in 0..<frames {
                    decode(nil, 0, frameSamples: UInt32(packet.frame_samples), into: &pcm)
                }
                concealedFrames &+= UInt64(frames)
                continue
            }
            guard payloadSize > 0 else {
                decodeErrors &+= 1
                continue
            }
            packets &+= 1
            payload.withUnsafeBufferPointer { bytes in
                decode(bytes.baseAddress, payloadSize,
                       frameSamples: UInt32(packet.frame_samples), into: &pcm)
            }
        }
    }

    private func decode(
        _ packet: UnsafePointer<UInt8>?,
        _ size: Int,
        frameSamples: UInt32,
        into pcm: inout [Float]
    ) {
        pcm.withUnsafeMutableBufferPointer { samples in
            let frames = plank_audio_decoder_decode(
                decoder, packet, size, frameSamples,
                samples.baseAddress, samples.count / 2
            )
            guard frames > 0 else {
                decodeErrors &+= 1
                return
            }
            let decoded = UnsafeBufferPointer(samples)
            windowLevel.add(interleaved: decoded, frames: Int(frames))
            _ = plank_audio_ring_write(ring.pointer, samples.baseAddress, UInt32(frames))
        }
    }

    private func summary(level: PlankAudioLevel, status: PlankAudioOutputStatus) -> String {
        if let error = status.error { return "Audio unavailable: \(error)" }
        let stats = ring.stats
        var transportStats = PlankVisionAudioStats()
        _ = plank_vision_transport_audio_stats(transport, &transportStats)
        let latency = (status.outputLatencySeconds + status.ioBufferSeconds) * 1000
        func ms(_ frames: UInt64) -> Double { Double(frames) / 48.0 }
        return "Audio \(stats.playing != 0 ? "playing" : "buffering") · packets \(packets) · " +
            "holes \(holes) · concealed \(concealedFrames) · drops \(transportStats.receive_drops) · " +
            "underruns \(stats.underruns)\n" +
            String(format: "queue %.0f/%.0f ms · output %.0f ms · trimmed %.0f ms · drift -%llu/+%llu",
                   ms(UInt64(stats.backlog_frames)), ms(UInt64(stats.target_frames)), latency,
                   ms(stats.frames_trimmed), stats.drift_frames_skipped, stats.drift_frames_repeated) +
            "\n" + level.summary + String(format: " · route %@ · system %.2f · mixer %.2f",
                                         status.route, status.systemVolume, status.mixerVolume)
    }
}
