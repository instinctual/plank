import CoreGraphics
import Combine
import Foundation
import QuartzCore
import SwiftUI
import UIKit

struct RemoteDesktopView: View {
    let host: HostBookmark
    @ObservedObject var client: PlankCoreClient
    @Binding var adjustment: PlankWindowAdjustment
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("plank.vision.keyboardFunctionKeyMode") private var keyboardFunctionKeyMode = KeyboardFunctionKeyMode.pc.rawValue
    @AppStorage(PlankAudioPreferences.volumeKey) private var audioVolume = 1.0
    @AppStorage(PlankAudioPreferences.mutedKey) private var audioMuted = false
    @State private var keyboardFocusGeneration = 0
    @State private var mouseReleaseGeneration = 0
    @State private var mouseTrackingGeneration = 0
    @AppStorage("plank.vision.pinSessionToolbar") private var toolbarPinned = false
    @State private var toolbar = PlankSessionToolbar()
    @State private var toolbarFocusGeneration = 0
    private var showingSessionControls: Bool { toolbar.panel != nil || adjustment.isAdjusting }
    @EnvironmentObject private var sessions: PlankVisionSessions
    private var ownsInput: Bool { sessions.selected == host.id }
    @EnvironmentObject private var controlWindows: PlankSessionControlWindows
    @StateObject private var mouseCapture = PlankMouseCaptureRequest()
    @AppStorage(PlankMouseSensitivity.storageKey) private var mouseSensitivity = PlankMouseSensitivity.defaultValue
    @AppStorage("plank.vision.timingCapture") private var timingCapture = false
    var body: some View {
        ZStack {
            Color.black

            sessionCanvas

            if let warning = client.audioWarning {
                Label(warning, systemImage: "speaker.slash")
                    .font(.callout).padding(10).glassBackgroundEffect()
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .allowsHitTesting(false)
            }

            if ownsInput {
                keyboardSurface
            } else if !client.waitingForWorkstation {
                // Activation is local. Never turn a selection pinch into a Host click.
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { sessions.activate(host.id) }
                    .accessibilityLabel("Control \(host.name)")
            }

            if client.waitingForWorkstation {
                VStack(spacing: 12) {
                    ProgressView(client.workstationStatus)
                    if !client.preparingMacDisplay {
                        Text("PLANK will reconnect automatically.")
                            .foregroundStyle(.secondary)
                    }
                    Button("Disconnect") { client.disconnectSession() }
                }
                .padding(24)
                .glassBackgroundEffect()
            }

#if PLANK_TABLET_RELAY
            if ownsInput { tabletWaitOverlay }
#endif
        }
        .ignoresSafeArea()
        .ornament(attachmentAnchor: .scene(.top), contentAlignment:
                    Alignment3D(horizontal: .center, vertical: .bottom, depth: .back)) {
            sessionControlsOrnament
                .padding(.bottom, 12)
        }
        .onAppear {
            toolbar.restore(pinned: toolbarPinned)
            mouseCapture.beginDesktop()
            applyAudioVolume()
            PlankTimingCapture.shared.setEnabled(timingCapture)
            handleScenePhase(scenePhase)
        }
        .onChange(of: ownsInput) { _, owns in
            if !owns { toolbar.restore(pinned: toolbarPinned) }
            handleScenePhase(scenePhase)
        }
        .onChange(of: showingSessionControls) { _, shown in
            NSLog("PLANK session controls: %@", shown ? "opened" : "closed")
            client.setSessionControlsPresented(shown)
            if shown { mouseReleaseGeneration &+= 1 }
            else { requestKeyboardFocus() }
        }
        .onChange(of: mouseSensitivity) { _, _ in client.refreshRelayCanvas() }
        .onChange(of: audioVolume) { _, _ in applyAudioVolume() }
        .onChange(of: audioMuted) { _, _ in applyAudioVolume() }
        .onChange(of: scenePhase) { _, phase in handleScenePhase(phase) }
        .onChange(of: client.waitingForWorkstation) { _, resuming in
            if resuming {
                adjustment = .inactive
                toolbar.restore(pinned: toolbarPinned)
            }
        }
#if PLANK_TABLET_RELAY
        .onChange(of: client.waitingForTablet) { _, waiting in
            if waiting { mouseReleaseGeneration &+= 1 }
        }
#endif
        .onDisappear {
            client.setTabletActive(false)
            client.setSessionControlsPresented(false)
            mouseCapture.endDesktop()
        }
    }

    private var sessionCanvas: some View {
            GeometryReader { proxy in
                ZStack {
                    VideoSurface(client: client)
                    if ownsInput, let frame = client.frameDimensions {
                        RemoteInputSurface(
                            releaseGeneration: mouseReleaseGeneration,
                            trackingGeneration: mouseTrackingGeneration,
                            controlsPresented: showingSessionControls,
                            toolbarFocusGeneration: toolbarFocusGeneration,
                            mouseSensitivity: mouseSensitivity,
                            controlWindows: controlWindows,
                            sceneInBackground: scenePhase == .background,
                            sceneIsActive: scenePhase == .active,
                            mouseCapture: mouseCapture,
                            frameDimensions: frame,
                            pointerPosition: { client.currentPointerPosition() },
                            onPointer: { location in
                                guard !showingSessionControls else { return }
                                sendPointer(location, in: proxy.size, frame: frame)
                            },
                            onButton: { number, pressed in
                                guard !showingSessionControls || !pressed else { return }
                                client.setMouseButton(number: number, pressed: pressed)
                                // Taking keyboard focus during mouse-down can cancel
                                // the gesture before its matching mouse-up arrives.
                                if !pressed && !showingSessionControls { requestKeyboardFocus() }
                            },
                            onScroll: { vertical, horizontal in
                                guard !showingSessionControls else { return }
                                requestKeyboardFocus()
                                client.scroll(vertical: vertical, horizontal: horizontal)
                            },
                            onWindowFocus: { effects in
                                // Mac Virtual Display can change the key
                                // window without a SwiftUI scene-phase change.
                                // PLANK's own session controls keep the tablet.
                                if let active = effects.tabletActive {
                                    client.setTabletActive(active && ownsInput && scenePhase == .active
                                                           && UIApplication.shared.isProtectedDataAvailable)
                                }
                                if effects.releaseMouse { mouseReleaseGeneration &+= 1 }
                                if effects.reacquireDesktop { requestKeyboardFocus() }
                            }
                        )
                    } else if client.frameDimensions == nil && !client.waitingForWorkstation {
                        VStack(spacing: 18) {
                            ProgressView()
                            Text("Starting secure stream from \(host.name)…")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

    }

    private var keyboardSurface: some View {
            KeyboardCapture(
                focusGeneration: keyboardFocusGeneration,
                functionKeyMode: KeyboardFunctionKeyMode(rawValue: keyboardFunctionKeyMode) ?? .pc,
                onCharacters: { characters in
                    guard !showingSessionControls else { return }
                    handleKeyboardCharacters(characters)
                },
                onKeyEvent: { code, pressed, modifiers in
                    guard !showingSessionControls || !pressed else { return }
                    client.sendKey(code: code, pressed: pressed, modifiers: modifiers)
                }
            )
            .allowsHitTesting(false)

    }

#if PLANK_TABLET_RELAY
    @ViewBuilder private var tabletWaitOverlay: some View {
        if client.waitingForTablet {
            if client.showingTabletWaitScreen {
                Color.black.ignoresSafeArea()
                VStack(spacing: 18) {
                    ProgressView()
                    Text(client.tabletSetupStage.title).font(.title2.weight(.semibold))
                    Text("Input will start when the workstation confirms the tablet is ready.")
                        .foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        Button("Continue without Wacom") { client.continueWithoutTablet() }
                        Button("Disconnect", role: .cancel) { client.disconnectSession() }
                    }
                    .buttonStyle(.bordered)
                }
                .multilineTextAlignment(.center)
                .padding(32)
                .frame(maxWidth: 580)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Text(client.tabletSetupStage.title).font(.headline)
                    if client.tabletSetupStage == .waitingForTablet {
                        Text("Make sure the tablet is on and move the pen.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if let window = client.tabletWaitWindow {
                        ProgressView(timerInterval: window, countsDown: false) {
                            HStack(spacing: 5) {
                                Text("Mouse and keyboard available in")
                                Text(timerInterval: window, countsDown: true).monospacedDigit().fixedSize()
                            }.font(.footnote)
                        } currentValueLabel: { EmptyView() }
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Button("Continue without Wacom") { client.continueWithoutTablet() }
                        .buttonStyle(.bordered)
                }
                .padding(18)
                .frame(width: 390, alignment: .leading)
                .glassBackgroundEffect()
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        } else if let notice = client.tabletTimeoutNotice {
            Text(notice)
                .padding(16)
                .glassBackgroundEffect()
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .allowsHitTesting(false)
        }
    }
#endif

    private func handleScenePhase(_ phase: ScenePhase) {
        if phase == .active && ownsInput && UIApplication.shared.isProtectedDataAvailable {
            client.setTabletActive(true)
            mouseTrackingGeneration &+= 1
            requestKeyboardFocus()
        } else {
            mouseReleaseGeneration &+= 1
            client.setTabletActive(false)
            if phase == .background { toolbar.restore(pinned: toolbarPinned) }
        }
    }

    private var sessionControlsOrnament: some View {
        Group {
            if !ownsInput {
                Button("Control \(host.name)", systemImage: "cursorarrow.click") {
                    sessions.activate(host.id)
                }
                .glassBackgroundEffect(in: Capsule())
            } else if adjustment.isAdjusting {
                HStack(spacing: 16) {
                    if adjustment == .moveOnly {
                        Text("Drag the bar to move. Resizing is unavailable.")
                    } else {
                        Text("Drag the bar to move or a corner to resize.")
                    }
                    Button("Done") { adjustment = .inactive }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.leading, 20)
                .padding(.trailing, 8)
                .padding(.vertical, 8)
                .glassBackgroundEffect(in: Capsule())
            } else if toolbar.expanded {
                PlankSessionControls(
                    host: host, client: client, metrics: client.toolbarMetrics,
                    controlWindows: controlWindows, toolbar: $toolbar,
                    volume: $audioVolume, muted: $audioMuted,
                    mouseSensitivity: $mouseSensitivity,
                    moveOrResize: {
                        adjustment = .moveOrResize(UUID())
                        toolbar.restore(pinned: toolbarPinned)
                    },
                    togglePin: {
                        toolbar.togglePin()
                        toolbarPinned = toolbar.pinned
                        returnFromToolbarButton()
                    }
                )
            } else {
                Button {
                    toolbar.reveal()
                    returnFromToolbarButton()
                } label: {
                    Image(systemName: audioMuted ? "speaker.slash.fill" : "slider.horizontal.3")
                        .font(.title3)
                        .frame(width: 56, height: 56)
                }
                .buttonStyle(.borderless)
                .glassBackgroundEffect(in: Circle())
                .accessibilityLabel("Show session toolbar")
                .accessibilityIdentifier("plank.toolbar.reveal")
            }
        }
        .background(SessionControlWindowMarker(owner: controlWindows))
        .task(id: toolbar) {
            guard toolbar.autoHides else { return }
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            toolbar.hideIfIdle()
        }
    }

    private func returnFromToolbarButton() {
        // A pin or reveal button can briefly become key without opening a
        // panel. Restore input only from this session's registered ornament.
        toolbarFocusGeneration &+= 1
        requestKeyboardFocus()
    }

    private func applyAudioVolume() {
        PlankAudioOutput.shared.setVolume(Float(audioVolume), muted: audioMuted)
    }

    private func requestKeyboardFocus() {
        keyboardFocusGeneration &+= 1
    }

    private func sendPointer(
        _ location: CGPoint,
        in availableSize: CGSize,
        frame: PlankFrameDimensions
    ) {
        guard let point = PlankDesktopCanvas(dimensions: frame).remotePoint(location, in: availableSize) else { return }
        client.movePointer(x: point.x, y: point.y, width: frame.width, height: frame.height)
    }

    private func handleKeyboardCharacters(_ characters: String) {
        for command in PlankSoftwareKeyboard.commands(for: characters) {
            switch command {
            case let .key(code, modifiers): client.pressKey(code: code, modifiers: modifiers)
            case let .text(value): client.sendText(value)
            }
        }
    }

}

private struct VideoSurface: UIViewRepresentable {
    let client: PlankCoreClient

    func makeCoordinator() -> Coordinator { Coordinator(client: client) }

    func makeUIView(context: Context) -> VideoSurfaceView {
        let view = VideoSurfaceView(frame: .zero)
        let id = context.coordinator.id
        view.onVideoFailure = { [weak client] message in
            client?.presentationFailed(surface: id, message: message)
        }
        client.registerVideoSurface(
            id: context.coordinator.id,
            frame: { [weak view] in view?.display($0) },
            cursor: { [weak view] in view?.displayCursor($0) },
            cursorShape: { [weak view] in view?.displayCursorShape($0) }
        )
        return view
    }

    func updateUIView(_ view: VideoSurfaceView, context: Context) {}

    static func dismantleUIView(_ view: VideoSurfaceView, coordinator: Coordinator) {
        coordinator.client.unregisterVideoSurface(id: coordinator.id)
    }

    @MainActor
    final class Coordinator {
        let id = UUID()
        let client: PlankCoreClient

        init(client: PlankCoreClient) { self.client = client }
    }
}

private final class VideoSurfaceView: UIView {
    private var dimensions: PlankFrameDimensions?
    private var cursor: PlankRemoteCursor?
    private let cursorOverlay = PlankCursorOverlay()
    private let metalVideo = PlankMetalVideoView(frame: .zero)
    var onVideoFailure: ((String) -> Void)? {
        didSet { metalVideo.onFailure = onVideoFailure }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
        isUserInteractionEnabled = false
        layer.contentsGravity = .resizeAspect
        addSubview(metalVideo)
        metalVideo.isHidden = true
        cursorOverlay.attach(to: layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func display(_ frame: PlankRenderedFrame?) {
        guard let frame else {
            metalVideo.isHidden = true
            metalVideo.clear()
            dimensions = nil
            cursorOverlay.hide()
            return
        }
        dimensions = PlankFrameDimensions(width: frame.width, height: frame.height)
        layoutVideo()
        metalVideo.isHidden = false
        metalVideo.display(frame)
        layoutCursor()
    }

    func displayCursor(_ cursor: PlankRemoteCursor?) {
        self.cursor = cursor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutCursor()
        CATransaction.commit()
    }

    func displayCursorShape(_ shape: PlankRemoteCursorShape?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorOverlay.setShape(shape)
        layoutCursor()
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutVideo()
        layoutCursor()
    }

    private func layoutVideo() {
        guard let dimensions, bounds.width > 0, bounds.height > 0 else {
            metalVideo.frame = bounds
            return
        }
        metalVideo.frame = PlankDesktopCanvas(dimensions: dimensions).rect(in: bounds.size)
    }

    private func layoutCursor() {
        guard let dimensions, let cursor,
              dimensions.width == cursor.frameWidth,
              dimensions.height == cursor.frameHeight,
              bounds.width > 0, bounds.height > 0 else {
            cursorOverlay.hide()
            return
        }
        let canvas = PlankDesktopCanvas(dimensions: dimensions).rect(in: bounds.size)
        let scale = canvas.width / CGFloat(dimensions.width)
        let pointer = CGPoint(
            x: canvas.minX + CGFloat(cursor.x) * scale,
            y: canvas.minY + CGFloat(cursor.y) * scale
        )
        cursorOverlay.place(at: pointer, scale: scale)
    }
}

/// Explicit ownership of the ornament's UIKit window. visionOS may host it
/// outside the desktop's UIWindowScene; scene equality is not an ownership test.
@MainActor
final class PlankSessionControlWindows: ObservableObject {
    private final class WeakWindow {
        weak var window: UIWindow?
        init(_ window: UIWindow) { self.window = window }
    }
    private var windows: [UUID: WeakWindow] = [:]
    @Published private(set) var generation = 0
    private var publicationScheduled = false

    var hasKeyWindow: Bool {
        // Only a registered window can prove controls ownership. A key
        // sibling in its scene can be the desktop itself, not the controls.
        windows.values.contains { $0.window?.isKeyWindow == true }
    }

    func register(_ newWindow: UIWindow?, marker: UUID) {
        guard windows[marker]?.window !== newWindow else { return }
        if let newWindow { windows[marker] = WeakWindow(newWindow) }
        else { windows.removeValue(forKey: marker) }
        // didMoveToWindow may run inside a SwiftUI update; notify observers
        // after that update, coalescing register/deregister in the same pass.
        if !publicationScheduled {
            publicationScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.publicationScheduled = false
                self.generation &+= 1
            }
        }
        NSLog("PLANK session controls window: attached=%d key=%d", newWindow != nil ? 1 : 0,
              newWindow?.isKeyWindow == true ? 1 : 0)
    }
}

struct SessionControlWindowMarker: UIViewRepresentable {
    let owner: PlankSessionControlWindows

    func makeUIView(context: Context) -> Marker {
        let view = Marker()
        view.owner = owner
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Marker, context: Context) {
        view.owner = owner
        owner.register(view.window, marker: view.identifier)
    }

    static func dismantleUIView(_ view: Marker, coordinator: ()) {
        view.owner?.register(nil, marker: view.identifier)
        view.owner = nil
    }

    final class Marker: UIView {
        weak var owner: PlankSessionControlWindows?
        let identifier = UUID()
        override func didMoveToWindow() {
            super.didMoveToWindow()
            owner?.register(window, marker: identifier)
        }
    }
}
