import CoreGraphics
import Combine
import Foundation
import QuartzCore
import SwiftUI
import UIKit

@MainActor
private final class PlankDisplayTimingHint: NSObject, ObservableObject {
    @Published private(set) var summary = "Display timing: automatic"
    private var displayLink: CADisplayLink?

    func start(enabled: Bool, prefer96: Bool) {
        // The link exists only for the explicit timing hint. Playback no longer
        // collects and publishes a second set of periodic display statistics.
        let requests96 = enabled && prefer96
        if requests96 && displayLink != nil { return }
        stop()
        guard requests96 else { return }
        summary = "Display timing: 96 Hz requested"
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(
            minimum: 96, maximum: 96, preferred: 96
        )
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        summary = "Display timing: automatic"
    }

    @objc private func tick(_ link: CADisplayLink) {}
}

struct RemoteDesktopView: View {
    let host: HostBookmark
    @ObservedObject var client: PlankCoreClient
    @Binding var adjustment: PlankWindowAdjustment
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("plank.vision.keyboardFunctionKeyMode") private var keyboardFunctionKeyMode = KeyboardFunctionKeyMode.pc.rawValue
    @AppStorage("plank.vision.showStatistics") private var showStatistics = false
    @AppStorage("plank.vision.debugPrefer96Hz") private var debugPrefer96Hz = false
    @AppStorage(PlankAudioPreferences.volumeKey) private var audioVolume = 1.0
    @AppStorage(PlankAudioPreferences.mutedKey) private var audioMuted = false
    @StateObject private var displayTiming = PlankDisplayTimingHint()
    @State private var keyboardFocusGeneration = 0
    @State private var mouseReleaseGeneration = 0
    @State private var mouseTrackingGeneration = 0
    @AppStorage("plank.vision.pinSessionToolbar") private var toolbarPinned = false
    @State private var toolbar = PlankSessionToolbar()
    @State private var toolbarFocusGeneration = 0
    private var showingSessionControls: Bool { toolbar.panel != nil || adjustment != .inactive }
    @StateObject private var controlWindows = PlankSessionControlWindows()
    @StateObject private var mouseCapture = PlankMouseCaptureRequest()
    @AppStorage(PlankMouseSensitivity.storageKey) private var mouseSensitivity = PlankMouseSensitivity.defaultValue
    @AppStorage("plank.vision.timingCapture") private var timingCapture = false
    var body: some View {
        ZStack {
            Color.black

            sessionCanvas

            VStack {
                HStack {
                    if let warning = client.audioWarning, !showStatistics {
                        Label(warning, systemImage: "speaker.slash")
                            .font(.callout).padding(10).glassBackgroundEffect()
                    }
                    if showStatistics {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(client.videoDiagnosticText)
                            Text(client.audioWarning ?? client.audioDiagnosticText)
                            Text(displayTiming.summary)
                        }
                        .font(.caption2.monospacedDigit())
                        .padding(8)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
                    }
                    Spacer()
                }
                Spacer()
            }
            .padding(12)
            .allowsHitTesting(false)

            keyboardSurface

            if client.resumingAfterSleep {
                VStack(spacing: 12) {
                    ProgressView("Resuming desktop…")
                    Button("Disconnect") { client.disconnectSession() }
                }
                .padding(24)
                .glassBackgroundEffect()
            }

#if PLANK_TABLET_RELAY
            tabletWaitOverlay
#endif
        }
        .ignoresSafeArea()
        .ornament(attachmentAnchor: .scene(.top), contentAlignment:
                    Alignment3D(horizontal: .center, vertical: .bottom, depth: .back)) {
            sessionControlsOrnament
                .padding(.bottom, 12)
        }
        // Scope this preference to the remote desktop. Pinning the PLANK
        // toolbar must not bring back the system controls below the picture.
        .persistentSystemOverlays(adjustment.systemOverlays(
            streaming: client.frameDimensions != nil && !client.resumingAfterSleep
        ))
        .onAppear {
            toolbar.restore(pinned: toolbarPinned)
            mouseCapture.beginDesktop()
            applyAudioVolume()
            PlankAudioOutput.shared.setSceneActive(scenePhase != .background)
            client.setVideoDiagnosticsEnabled(showStatistics)
            PlankTimingCapture.shared.setEnabled(timingCapture)
            client.setTabletActive(scenePhase == .active)
            updateDisplayTiming()
            requestKeyboardFocus()
        }
        .onChange(of: showStatistics) { _, enabled in
            client.setVideoDiagnosticsEnabled(enabled)
            updateDisplayTiming()
        }
        .onChange(of: debugPrefer96Hz) { _, _ in updateDisplayTiming() }
        .onChange(of: showingSessionControls) { _, shown in
            NSLog("PLANK session controls: %@", shown ? "opened" : "closed")
            if shown { mouseReleaseGeneration &+= 1 }
            else { requestKeyboardFocus() }
        }
        .onChange(of: audioVolume) { _, _ in applyAudioVolume() }
        .onChange(of: audioMuted) { _, _ in applyAudioVolume() }
        .onChange(of: scenePhase) { _, phase in handleScenePhase(phase) }
        .onChange(of: client.resumingAfterSleep) { _, resuming in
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
            mouseCapture.endDesktop()
            client.setVideoDiagnosticsEnabled(false)
            displayTiming.stop()
        }
    }

    private var sessionCanvas: some View {
            GeometryReader { proxy in
                ZStack {
                    VideoSurface(client: client)
                    if let frame = client.frameDimensions {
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
                                    client.setTabletActive(active)
                                }
                                if effects.releaseMouse { mouseReleaseGeneration &+= 1 }
                                if effects.reacquireDesktop { requestKeyboardFocus() }
                            }
                        )
                    } else {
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
                    Color.black
                        .ignoresSafeArea()
                    VStack(spacing: 18) {
                        ProgressView()
                        Text("Connecting Wacom tablet…")
                            .font(.title2.weight(.semibold))
                        Text(client.tabletRelayStatus)
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text("Mouse, keyboard, and pen input will start when the workstation confirms the tablet is ready.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 14) {
                            Button("Continue without Wacom") {
                                client.continueWithoutTablet()
                            }
                            Button("Disconnect", role: .cancel) {
                                client.disconnectSession()
                            }
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(32)
                    .frame(maxWidth: 580)
                } else {
                    VStack {
                        HStack {
                            Spacer()
                            VStack(alignment: .leading, spacing: 8) {
                                ProgressView("Checking Wacom Relay…")
                                Text(client.tabletRelayStatus)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                Button("Continue without Wacom") {
                                    client.continueWithoutTablet()
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(14)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: 380)
                        }
                        Spacer()
                    }
                    .padding(20)
                }
            }
    }
#endif

    private func handleScenePhase(_ phase: ScenePhase) {
            // Audio follows visibility, not focus: looking at another window
            // keeps the stream audible.
            PlankAudioOutput.shared.setSceneActive(phase != .background)
            if phase == .active {
                client.setTabletActive(true)
                mouseTrackingGeneration &+= 1
                requestKeyboardFocus()
            } else {
                mouseReleaseGeneration &+= 1
                // An ornament can move keyboard focus to its own UIWindow
                // without moving away from this session. The input coordinator
                // evaluates the registered window instead of treating every
                // inactive notification as a departure.
                if phase == .background {
                    toolbar.restore(pinned: toolbarPinned)
                    client.setTabletActive(false)
                }
            }
    }

    private var sessionControlsOrnament: some View {
        Group {
            if adjustment != .inactive {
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

    private func updateDisplayTiming() {
        displayTiming.start(
            enabled: showStatistics,
            prefer96: debugPrefer96Hz && (host.streamFrameRate == 24 || host.streamFrameRate == 48)
        )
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
        for character in characters {
            switch character {
            case "\r", "\n":
                client.pressKey(code: 0x0D)
            case "\t":
                client.pressKey(code: 0x09)
            case "\u{8}", "\u{7f}":
                client.pressKey(code: 0x08)
            case "\u{1b}":
                client.pressKey(code: 0x1B)
            default:
                if let key = physicalKey(for: character) {
                    client.pressKey(code: key.code, modifiers: key.shifted ? 0x01 : 0)
                } else {
                    client.sendText(String(character))
                }
            }
        }
    }

    private func physicalKey(for character: Character) -> (code: UInt16, shifted: Bool)? {
        if let ascii = character.asciiValue {
            if ascii >= Character("a").asciiValue!, ascii <= Character("z").asciiValue! {
                return (UInt16(ascii - Character("a").asciiValue! + 0x41), false)
            }
            if ascii >= Character("A").asciiValue!, ascii <= Character("Z").asciiValue! {
                return (UInt16(ascii - Character("A").asciiValue! + 0x41), true)
            }
            if ascii >= Character("0").asciiValue!, ascii <= Character("9").asciiValue! {
                return (UInt16(ascii), false)
            }
        }
        switch character {
        case " ": return (0x20, false)
        case "!": return (0x31, true)
        case "@": return (0x32, true)
        case "#": return (0x33, true)
        case "$": return (0x34, true)
        case "%": return (0x35, true)
        case "^": return (0x36, true)
        case "&": return (0x37, true)
        case "*": return (0x38, true)
        case "(": return (0x39, true)
        case ")": return (0x30, true)
        case ";": return (0xBA, false)
        case ":": return (0xBA, true)
        case "=": return (0xBB, false)
        case "+": return (0xBB, true)
        case ",": return (0xBC, false)
        case "<": return (0xBC, true)
        case "-": return (0xBD, false)
        case "_": return (0xBD, true)
        case ".": return (0xBE, false)
        case ">": return (0xBE, true)
        case "/": return (0xBF, false)
        case "?": return (0xBF, true)
        case "`": return (0xC0, false)
        case "~": return (0xC0, true)
        case "[": return (0xDB, false)
        case "{": return (0xDB, true)
        case "\\": return (0xDC, false)
        case "|": return (0xDC, true)
        case "]": return (0xDD, false)
        case "}": return (0xDD, true)
        case "'": return (0xDE, false)
        case "\"": return (0xDE, true)
        default: return nil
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
    private var cursorShape: PlankRemoteCursorShape?
    private let cursorLayer = CALayer()
    private let cursorFallback = CALayer()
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
        cursorLayer.contentsGravity = .resize
        cursorLayer.isHidden = true
        layer.addSublayer(cursorLayer)
        cursorFallback.bounds = CGRect(x: 0, y: 0, width: 12, height: 12)
        cursorFallback.cornerRadius = 6
        cursorFallback.borderWidth = 2
        cursorFallback.borderColor = UIColor.cyan.cgColor
        cursorFallback.isHidden = true
        layer.addSublayer(cursorFallback)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func display(_ frame: PlankRenderedFrame?) {
        guard let frame else {
            metalVideo.isHidden = true
            metalVideo.clear()
            dimensions = nil
            cursorLayer.isHidden = true
            cursorFallback.isHidden = true
            return
        }
        dimensions = PlankFrameDimensions(width: frame.width, height: frame.height)
        layoutVideo()
        metalVideo.isHidden = false
        metalVideo.display(frame.pixelBuffer, bt709: frame.bt709)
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
        cursorShape = shape
        cursorLayer.contents = nil
        if let shape,
           let provider = CGDataProvider(data: shape.pixels as CFData),
           let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) {
            let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
                CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
            )
            cursorLayer.contents = CGImage(
                width: shape.width,
                height: shape.height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: shape.width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            )
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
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
            cursorLayer.isHidden = true
            cursorFallback.isHidden = true
            return
        }
        let canvas = PlankDesktopCanvas(dimensions: dimensions).rect(in: bounds.size)
        let scale = canvas.width / CGFloat(dimensions.width)
        let pointer = CGPoint(
            x: canvas.minX + CGFloat(cursor.x) * scale,
            y: canvas.minY + CGFloat(cursor.y) * scale
        )
        guard let cursorShape else {
            cursorLayer.isHidden = true
            cursorFallback.position = pointer
            cursorFallback.isHidden = false
            return
        }
        cursorFallback.isHidden = true
        guard cursorShape.visible, cursorLayer.contents != nil else {
            cursorLayer.isHidden = true
            return
        }
        // Limit the minimum size to half the Host cursor. Full-size Host
        // artwork overwhelms small controls in a spatial desktop window.
        let cursorScale = min(max(scale, 0.5), 1)
        cursorLayer.frame = CGRect(
            x: pointer.x - CGFloat(cursorShape.hotspotX) * cursorScale,
            y: pointer.y - CGFloat(cursorShape.hotspotY) * cursorScale,
            width: CGFloat(cursorShape.width) * cursorScale,
            height: CGFloat(cursorShape.height) * cursorScale
        )
        cursorLayer.isHidden = false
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
