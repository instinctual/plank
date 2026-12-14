import AVFAudio
import Foundation
#if os(macOS)
import AppKit
import CoreAudio
#endif

/// Native Apple playback for Host audio. Every engine and session change
/// runs on one serial queue, never on the main actor. Playback starts only for
/// an active session in a foreground scene, and any interruption, route or
/// configuration change, or media-services reset discards queued audio before
/// playing again so nothing stale is heard.
final class PlankAudioOutput: @unchecked Sendable {
    static let shared = PlankAudioOutput()

    private let queue = DispatchQueue(label: "la.instinctual.plank.audio-output",
                                      qos: .userInitiated)
    private let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!

    // Queue-confined state.
    private var engine: AVAudioEngine?
    private var source: AVAudioSourceNode?
    private var configurationObserver: NSObjectProtocol?
    private var ring: PlankAudioRingHandle?
    private var sceneActive = true
#if os(visionOS)
    private var sessions: [UUID: PlankAudioRingHandle] = [:]
    private var selected: UUID?

    func focus(_ id: UUID, active: Bool) {
        queue.async { [self] in
            if active {
                guard selected != id else { return }
                selected = id
            } else {
                guard selected == id else { return }
                selected = nil
            }
            switchOutput(to: selected.flatMap { sessions[$0] })
        }
    }

    private func switchOutput(to next: PlankAudioRingHandle?) {
        guard ring !== next else { return }
        if let ring {
            plank_audio_ring_request_flush(ring.pointer)
            tearDownEngine(deactivate: next == nil)
        }
        ring = next
        lastError = nil
        if let next {
            // Discard everything decoded while another desktop owned playback.
            plank_audio_ring_request_flush(next.pointer)
            startIfPossible()
        }
    }
#endif
    private var interrupted = false
    private var volume = PlankAudioPreferences.volume()
    private var muted = PlankAudioPreferences.muted()
    private var outputLatency: Double = 0
    private var ioBufferDuration: Double = 0
    private var route = "-"
    private var lastError: String?

#if os(macOS)
    private var systemVolume = Float.nan
#else
    private var systemVolume: Float { AVAudioSession.sharedInstance().outputVolume }
#endif

    private init() {
#if os(macOS)
        let center = NSWorkspace.shared.notificationCenter
        _ = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [weak self] _ in self?.setSceneActive(false) }
        _ = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in self?.setSceneActive(true) }
#else
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()
        _ = center.addObserver(forName: AVAudioSession.interruptionNotification,
                               object: session, queue: nil) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let began = raw.flatMap(AVAudioSession.InterruptionType.init) == .began
            guard let self else { return }
            self.queue.async { self.handleInterruption(began: began) }
        }
        _ = center.addObserver(forName: AVAudioSession.routeChangeNotification,
                               object: session, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.restart(reason: "route change") }
        }
        _ = center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                               object: session, queue: nil) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.rebuild(reason: "media services reset") }
        }
#endif
    }

    /// Starts playback of a new session's queue, replacing any previous one.
    func begin(_ ring: PlankAudioRingHandle, owner: UUID) {
        queue.sync {
#if os(visionOS)
            sessions[owner] = ring
            if selected == owner { switchOutput(to: ring) }
#else
            if self.ring != nil { tearDownEngine(deactivate: false) }
            self.ring = ring
            interrupted = false
            startIfPossible()
#endif
        }
    }

    /// Stops and discards playback for this session. A late call for an older
    /// session never stops a newer one.
    func end(_ ring: PlankAudioRingHandle) {
        queue.sync {
#if os(visionOS)
            sessions = sessions.filter { $0.value !== ring }
#endif
            guard self.ring === ring else { return }
            plank_audio_ring_request_flush(ring.pointer)
            tearDownEngine(deactivate: true)
            self.ring = nil
            lastError = nil
        }
    }

    /// Without the background audio mode playback cannot continue in the
    /// background; stop there and resume with a fresh queue on return.
    func setSceneActive(_ active: Bool) {
        queue.async { [self] in
            guard sceneActive != active else { return }
            sceneActive = active
            if active {
                restart(reason: "scene active")
            } else if let ring {
                plank_audio_ring_request_flush(ring.pointer)
#if os(macOS)
                tearDownEngine(deactivate: false)
#else
                engine?.stop()
#endif
            }
        }
    }

    func setVolume(_ volume: Float, muted: Bool) {
        queue.async { [self] in
            self.volume = min(max(volume, 0), 1)
            self.muted = muted
            applyVolume()
        }
    }

    var playbackError: String? { queue.sync { lastError } }

    var status: PlankAudioOutputStatus {
        queue.sync {
            PlankAudioOutputStatus(
                outputLatencySeconds: outputLatency,
                ioBufferSeconds: ioBufferDuration,
                error: lastError,
                route: route,
                systemVolume: systemVolume,
                mixerVolume: engine?.mainMixerNode.outputVolume ?? 0
            )
        }
    }

    // MARK: - Queue-confined

    private func startIfPossible() {
        guard let ring, sceneActive, !interrupted else { return }
        do {
#if !os(macOS)
            let session = AVAudioSession.sharedInstance()
            // Mix rather than interrupt other apps: a desktop stream is often
            // silent and should not stop the user's own audio.
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            // Plain stereo: Host left/right stay fixed to the ears instead of
            // being rendered from the window's position.
#if os(visionOS)
            try? session.setIntendedSpatialExperience(.bypassed)
#endif
            try? session.setPreferredSampleRate(48_000)
            try? session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
#endif
            if engine == nil { buildEngine(ring) }
            guard let engine else { return }
            applyVolume()
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
#if os(macOS)
            outputLatency = engine.outputNode.presentationLatency
            readDevice()
#else
            outputLatency = session.outputLatency
            ioBufferDuration = session.ioBufferDuration
            route = session.currentRoute.outputs
                .map { "\($0.portType.rawValue)×\($0.channels?.count ?? 0)" }
                .joined(separator: "+")
            NSLog("PLANK audio output: route=%@ channels=%d sampleRate=%.0f systemVolume=%.2f mixer=%.2f",
                  route, Int(engine.outputNode.outputFormat(forBus: 0).channelCount),
                  session.sampleRate, session.outputVolume, engine.mainMixerNode.outputVolume)
#endif
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            NSLog("PLANK audio output could not start: %@", error.localizedDescription)
        }
    }

    private func buildEngine(_ ring: PlankAudioRingHandle) {
        let engine = AVAudioEngine()
        let source = AVAudioSourceNode(format: format) { isSilence, _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
                return kAudioUnitErr_InvalidParameter
            }
            if plank_audio_ring_read(ring.pointer, left, right, frameCount) == 0 {
                isSilence.pointee = true
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.queue.async {
#if os(macOS)
                self.rebuild(reason: "engine configuration change")
#else
                self.restart(reason: "engine configuration change")
#endif
            }
        }
        self.engine = engine
        self.source = source
    }

    private func tearDownEngine(deactivate: Bool) {
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
        }
        configurationObserver = nil
        engine?.stop()
        if let engine, let source { engine.detach(source) }
        engine = nil
        source = nil
#if !os(macOS)
        if deactivate {
            try? AVAudioSession.sharedInstance().setActive(
                false, options: .notifyOthersOnDeactivation
            )
        }
#endif
    }

    private func applyVolume() {
        engine?.mainMixerNode.outputVolume = muted ? 0 : volume
    }

#if os(macOS)
    private func readDevice() {
        route = "unavailable"
        ioBufferDuration = 0
        systemVolume = .nan
        guard let device = try? AudioHardwareSystem.shared.defaultOutputDevice else { return }
        route = (try? device.name) ?? "Output"
        let rate = engine?.outputNode.outputFormat(forBus: 0).sampleRate ?? 0
        if rate > 0, let frames = try? device.bufferFrameSize {
            ioBufferDuration = Double(frames) / rate
        }

        // Some devices have no volume control for the main output.
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<Float>.size)
        _ = AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &systemVolume)
    }
#else
    private func handleInterruption(began: Bool) {
        guard let ring else { return }
        plank_audio_ring_request_flush(ring.pointer)
        interrupted = began
        if began {
            engine?.stop()
            NSLog("PLANK audio interrupted")
        } else {
            NSLog("PLANK audio interruption ended; resuming with a fresh queue")
            startIfPossible()
        }
    }

#endif
    private func restart(reason: String) {
        guard let ring else { return }
        plank_audio_ring_request_flush(ring.pointer)
        if let engine, !engine.isRunning, let source {
            // A configuration change can leave the graph disconnected.
            engine.connect(source, to: engine.mainMixerNode, format: format)
        }
        NSLog("PLANK audio restarting after %@", reason)
        startIfPossible()
    }

    private func rebuild(reason: String) {
        guard let ring else { return }
        plank_audio_ring_request_flush(ring.pointer)
        tearDownEngine(deactivate: false)
        NSLog("PLANK audio rebuilding after %@", reason)
        startIfPossible()
    }
}
