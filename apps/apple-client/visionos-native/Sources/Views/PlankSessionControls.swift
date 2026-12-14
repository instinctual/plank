import SwiftUI

/// This ornament owns both the compact toolbar and its native popovers.
/// Registering both windows keeps a Wacom link alive during a focus change.
struct PlankSessionControls: View {
    typealias Panel = PlankSessionToolbar.Panel

    let host: HostBookmark
    @ObservedObject var client: PlankCoreClient
    @ObservedObject var metrics: PlankToolbarMetrics
    let controlWindows: PlankSessionControlWindows
    @Binding var toolbar: PlankSessionToolbar
    @Binding var volume: Double
    @Binding var muted: Bool
    @Binding var mouseSensitivity: Double
    let moveOrResize: () -> Void
    let togglePin: () -> Void

    @Environment(\.openWindow) private var openWindow
    @State private var bitrateMbps: Double?

    private var reading: PlankToolbarReadings { metrics.readings }
    private var relayConnected: Bool {
#if PLANK_TABLET_RELAY
        if client.tabletReady || client.usbInputStatus.hasDevice { return true }
#endif
#if PLANK_PENCIL_RELAY_RECEIVER
        return client.pencilRelay.connected
#else
        return false
#endif
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: togglePin) {
                Image(systemName: toolbar.pinned ? "pin.fill" : "pin")
                    .frame(width: 48, height: 54)
            }
            .accessibilityLabel(toolbar.pinned ? "Unpin and collapse toolbar" : "Pin toolbar")
            .accessibilityIdentifier("plank.toolbar.pin")
            separator
            control(.performance) { metric("FPS", reading.fpsText, width: 74) }
            separator
            control(.video) { metric("Video", reading.videoText, width: 122) }
            separator
            metric("Loss", reading.beforeText, width: 103)
                .accessibilityLabel("Video loss before FEC")
                .accessibilityValue(reading.beforeText)
            separator
            metric("RTT", reading.rttText, width: 84)
            separator
            control(.target) {
                VStack(spacing: 2) {
                    Text("Encoder Target").font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 5) {
                        Text(targetText).monospacedDigit().font(.headline)
                        Image(systemName: toolbar.panel == .target ? "chevron.up" : "chevron.down")
                            .font(.caption2.bold())
                    }
                    .foregroundStyle(.cyan)
                }
                .frame(minWidth: 147, minHeight: 54)
            }
            separator
            control(.audio) {
                Image(systemName: muted || volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 52, height: 54)
            }
#if PLANK_TABLET_RELAY || PLANK_PENCIL_RELAY_RECEIVER
            control(.pen) {
                Image(systemName: "pencil")
                    .overlay(alignment: .bottomTrailing) {
                        if relayConnected {
                            Circle().fill(.green).frame(width: 8, height: 8).offset(x: 6, y: 2)
                        }
                    }
                    .frame(width: 52, height: 54)
            }
            .accessibilityValue(relayConnected ? "Connected" : "Not connected")
#endif
            control(.controls) {
                Image(systemName: "slider.horizontal.3").frame(width: 52, height: 54)
            }
        }
        .buttonStyle(.borderless)
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
        .glassBackgroundEffect(in: Capsule())
    }

    private var separator: some View {
        Divider().frame(height: 34).accessibilityHidden(true)
    }

    private func metric(_ title: String, _ value: String, width: CGFloat) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit())
        }
        .frame(minWidth: width, minHeight: 54)
        .accessibilityElement(children: .combine)
    }

    private func control<Label: View>(_ item: Panel, @ViewBuilder label: () -> Label) -> some View {
        Button {
            toolbar.show(item)
        } label: {
            label()
                .contentShape(Capsule())
                .background(.white.opacity(toolbar.panel == item ? 0.14 : 0), in: Capsule())
        }
        .accessibilityLabel(item.rawValue)
        .popover(isPresented: Binding(
            get: { toolbar.panel == item },
            set: { if !$0 { toolbar.dismiss(item) } }
        ), arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(item.rawValue).font(.title3.bold())
                    Spacer()
                    if item == .target {
                        Text(targetText).monospacedDigit()
                    } else {
                        Button { toolbar.dismiss(item) } label: {
                            Image(systemName: "xmark").frame(width: 30, height: 30)
                        }
                        .buttonBorderShape(.circle)
                        .accessibilityLabel("Close")
                    }
                }
                panel(item)
            }
            .buttonStyle(.automatic)
            .lineLimit(nil)
            .padding(24)
            .frame(width: (item == .video || item == .pen) ? 470 : (item == .performance ? 430 : 388))
            .background(SessionControlWindowMarker(owner: controlWindows))
        }
    }

    @ViewBuilder private func panel(_ item: Panel) -> some View {
        switch item {
        case .performance:
            PlankPerformanceReadings(reading: reading)
            Button {
                if toolbar.openPerformanceWindow(sessionActive: client.hasActiveDesktopSession) {
                    openWindow(id: PlankSessionToolbar.performanceWindowID, value: host.id)
                }
            } label: {
                Label("Open in Window", systemImage: "macwindow.on.rectangle")
                    .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("plank.performance.openWindow")
        case .video:
            videoDetails
        case .target:
            encoderTarget
        case .audio:
            audio
        case .pen:
            tablet
        case .controls:
            session
        }
    }

    @ViewBuilder private var videoDetails: some View {
        if let video = client.activeVideo, let topology = client.sessionTopology {
            LabeledContent("Desktop", value: "\(topology.desktopWidth) × \(topology.desktopHeight)")
            LabeledContent("Stream rate", value: "\(host.streamFrameRate) fps")
            LabeledContent("Capture", value: video.capture.title)
            LabeledContent("Encoder", value: video.profile.encoder)
            LabeledContent("Profile", value: video.profile.title)
            LabeledContent("Color", value: video.profile.apple ? "Full-range BT.709" : "RGB identity")
            LabeledContent("Decoder", value: "VideoToolbox")
            if let received = reading.receivedFrames, let decoded = reading.decodedFrames {
                LabeledContent("Received / decoded", value: "\(received) / \(decoded)")
            }
            if let drops = reading.droppedFrames {
                LabeledContent("Receive drops", value: String(drops))
            }
            if let mtu = client.activePayload {
                LabeledContent("PLANK QUIC MTU", value: "\(mtu) bytes")
            }
            if let route = client.activeRoute {
                Text(route).font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            ProgressView("Waiting for stream details…")
        }
    }

    private var targetText: String {
        guard let status = client.liveBitrate else { return "—" }
        if let bitrateMbps { return StreamBitrate.megabitsLabel(Int((bitrateMbps * 1000).rounded())) }
        let kbps = status.pending ? status.currentKbps : (status.acceptedKbps ?? status.currentKbps)
        return StreamBitrate.megabitsLabel(kbps)
    }

    @ViewBuilder private var encoderTarget: some View {
        if let status = client.liveBitrate, status.supported {
            Slider(value: Binding(get: { displayedMbps(status) }, set: { mbps in
                bitrateMbps = mbps
                client.chooseLiveBitrate(Int((mbps * 1000).rounded()), final: false)
            }), in: Double(StreamBitrate.minimumKbps) / 1000...Double(StreamBitrate.maximumKbps) / 1000,
               step: Double(StreamBitrate.stepKbps) / 1000) { editing in
                if !editing { finishBitrate() }
            }
            .accessibilityLabel("Live encoder target")
            .tint(.cyan)
            .onDisappear { finishBitrate() }
            HStack {
                Text("10")
                Spacer()
                if status.pending { Text("Applying…") }
                Spacer()
                Text("150")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        } else {
            Text("Live bitrate adjustment is unavailable for this stream.").foregroundStyle(.secondary)
        }
    }

    private func finishBitrate() {
        guard let bitrateMbps else { return }
        client.chooseLiveBitrate(Int((bitrateMbps * 1000).rounded()), final: true)
        self.bitrateMbps = nil
    }

    private func displayedMbps(_ status: PlankLiveBitrateStatus) -> Double {
        let kbps = status.pending ? status.currentKbps : (status.acceptedKbps ?? status.currentKbps)
        return bitrateMbps ?? Double(kbps) / 1000
    }

    private var audio: some View {
        HStack(spacing: 14) {
            Button { muted.toggle() } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
            .accessibilityLabel(muted ? "Unmute workstation audio" : "Mute workstation audio")
            Slider(value: $volume, in: 0...1)
                .disabled(muted)
                .accessibilityLabel("Workstation audio volume")
            Text(muted ? "Muted" : "\(Int((volume * 100).rounded()))%").monospacedDigit()
        }
    }

    @ViewBuilder private var tablet: some View {
#if PLANK_TABLET_RELAY
        LabeledContent("USB keyboard", value: client.usbInputStatus.label(2, enabled: host.usbInputMask))
        LabeledContent("USB mouse", value: client.usbInputStatus.label(4, enabled: host.usbInputMask))
        LabeledContent("Wacom tablet", value: client.tabletStatusTitle)
        if let transport = client.tabletRelayTransport {
            LabeledContent("Connection", value: transport)
        }
        if !client.tabletReady {
            Text(client.waitingForTablet ? client.tabletSetupStage.title : client.tabletRelayStatus)
                .font(.footnote).foregroundStyle(.secondary)
            PlankTabletRetryButton(client: client)
        }
#endif
#if PLANK_PENCIL_RELAY_RECEIVER
        Divider()
        PlankPencilImageSessionControls(receiver: client.pencilRelay)
#endif
    }

    @ViewBuilder private var session: some View {
        VStack(spacing: 8) {
            LabeledContent("Headset mouse speed", value: "\(Int((PlankMouseSensitivity.normalized(mouseSensitivity) * 100).rounded()))%")
                .monospacedDigit()
            Slider(value: Binding(
                get: { PlankMouseSensitivity.normalized(mouseSensitivity) },
                set: { mouseSensitivity = PlankMouseSensitivity.normalized($0) }
            ), in: PlankMouseSensitivity.minimum...PlankMouseSensitivity.maximum, step: 0.05)
            .tint(.cyan)
            .accessibilityLabel("Headset mouse speed")
        }
        Button(action: moveOrResize) {
            Label("Move or Resize Window", systemImage: "arrow.up.left.and.arrow.down.right")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityHint("Shows the window bar, close button and resize handles.")
        .accessibilityIdentifier("plank.resize-window")
        Button {
            toolbar.dismiss(.controls)
            openWindow(id: "plank-browser")
        } label: {
            Label("Show Bookmarks", systemImage: "bookmark")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("plank.open-bookmarks")
    }
}

/// Both presentations use the existing one-second toolbar sample. No extra
/// transport polling, logging, or display callbacks are needed.
private struct PlankPerformanceReadings: View {
    let reading: PlankToolbarReadings

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            group("Transport", "Video received", reading.videoText, "Round trip", reading.rttText)
            Divider()
            group("Video packet loss", "Before FEC", reading.beforeText, "After FEC", reading.afterText,
                  recovered: reading.lossAfter == 0)
            Divider()
            group("Playback", "Rendered FPS", reading.fpsText, "Decoded", reading.decodedText)
            LabeledContent("Decode time", value: reading.decodeText).monospacedDigit()
        }
    }

    private func group(_ heading: String, _ first: String, _ firstValue: String,
                       _ second: String, _ secondValue: String, recovered: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(heading).font(.headline)
            HStack(spacing: 16) {
                measurement(first, firstValue, recovered: false)
                Divider().frame(height: 40)
                measurement(second, secondValue, recovered: recovered)
            }
        }
    }

    private func measurement(_ label: String, _ value: String, recovered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.callout).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit())
                .foregroundStyle(recovered ? Color.mint : Color.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct PlankPerformanceWindow: View {
    @ObservedObject var client: PlankCoreClient
    @ObservedObject var metrics: PlankToolbarMetrics
    let controlWindows: PlankSessionControlWindows
    let bookmarkID: UUID
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Performance").font(.title2.bold())
            if client.hasActiveDesktopSession {
                PlankPerformanceReadings(reading: metrics.readings)
            } else {
                // A system can keep the last visible window after dismissal.
                Label("Use the close button below the window.", systemImage: "xmark.circle")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(30)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            if scenePhase == .active && client.hasActiveDesktopSession {
                SessionControlWindowMarker(owner: controlWindows)
            }
        }
        .onChange(of: client.hasActiveDesktopSession, initial: true) { _, active in
            if !active { dismissWindow(id: PlankSessionToolbar.performanceWindowID, value: bookmarkID) }
        }
    }
}
