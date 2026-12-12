import Combine
import SwiftUI
import UIKit

/// The window belongs to the user. Media and input belong only to a live session.
struct PlankDesktopWindow: View {
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    @SceneStorage("plank.vision.desktopBookmark") private var previousBookmark: String?
    @AppStorage("plank.vision.allowWindowResizing") private var allowWindowResizing = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openWindow) private var openWindow
    @State private var resetGeneration = 0

    private var liveID: UUID? {
        client.hasActiveDesktopSession ? client.activeHostID : nil
    }

    var body: some View {
        let id = liveID ?? previousBookmark.flatMap(UUID.init(uuidString:))
                        ?? (client.canRetrySession ? client.activeHostID : nil)
        ZStack {
            if let host = store.hosts.first(where: { $0.id == id }) {
                desktop(for: host)
            } else {
                disconnected(host: nil)
            }
        }
        .onChange(of: liveID, initial: true) { _, id in
            // Never persist a login or begin a connection during scene restoration.
            if let id { previousBookmark = id.uuidString }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            updateActivity(phase, unlocked: UIApplication.shared.isProtectedDataAvailable)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            updateActivity(scenePhase, unlocked: false)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            updateActivity(scenePhase, unlocked: true)
        }
        .onDisappear {
            // A user closing the window must release the Host. Replacing the
            // live content with the reconnect controls must not close it twice.
            if client.hasActiveDesktopSession { client.disconnectSession() }
        }
    }

    private func updateActivity(_ phase: ScenePhase, unlocked: Bool) {
        client.desktopActivity(active: phase == .active && unlocked,
                               background: phase == .background || !unlocked)
    }

    private func desktop(for host: HostBookmark) -> some View {
        let topology = liveID == host.id ? client.sessionTopology : nil
        let layout = PlankWindowSize(
            bookmarkID: host.id,
            pixelWidth: topology?.desktopWidth ?? host.desktopDimensions.width,
            pixelHeight: topology?.desktopHeight ?? host.desktopDimensions.height
        )
        let minimum = layout.size(width: PlankWindowSize.widths.lowerBound)
        let maximum = layout.size(width: PlankWindowSize.widths.upperBound)
        return ZStack {
            if liveID == host.id {
                RemoteDesktopView(host: host, client: client, allowWindowResizing: $allowWindowResizing) {
                    PlankWindowSize.reset(host.id)
                    resetGeneration &+= 1
                }
                .id(host.id)
            } else {
                disconnected(host: host)
            }
        }
        .frame(minWidth: minimum.width, maxWidth: maximum.width,
               minHeight: minimum.height, maxHeight: maximum.height)
        .background {
            WindowGeometryConfigurator(layout: layout, allowsResize: allowWindowResizing,
                                       resetGeneration: resetGeneration)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    private func disconnected(host: HostBookmark?) -> some View {
        VStack(spacing: 16) {
            if client.isClosingSession {
                ProgressView("Disconnecting…")
            } else if let host, client.canResumeDesktop(for: host) {
                if case let .failed(message) = client.phase {
                    Text(message).foregroundStyle(.secondary).lineLimit(3)
                } else {
                    Text("Disconnected from \(host.name)")
                }
            } else {
                if case let .failed(message) = client.phase, client.activeHostID == host?.id {
                    Text(message).foregroundStyle(.secondary).lineLimit(3)
                } else {
                    Text("No active session")
                }
            }
            HStack {
                if let host, client.canResumeDesktop(for: host) {
                    Button("Reconnect") { client.resumeDesktop(for: host) }
                        .buttonStyle(.borderedProminent)
                }
                Button("Show Workstations") { openWindow(id: "plank-browser") }
            }
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: 540)
        .glassBackgroundEffect()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension PlankCoreClient {
    func canResumeDesktop(for host: HostBookmark) -> Bool {
        guard matchesDestination(host), !isClosingSession else { return false }
        switch phase {
        case .authenticated: return true
        case .failed: return canRetrySession
        default: return false
        }
    }

    func resumeDesktop(for host: HostBookmark) {
        guard canResumeDesktop(for: host) else { return }
        if case .failed = phase {
            retrySession(displaySize: host.spatialDisplaySize,
                         frameRate: host.streamFrameRate,
                         videoBitrateKbps: host.videoBitrateKbps,
                         secondDisplaySize: host.secondDisplaySize)
        } else {
            startSession(displaySize: host.spatialDisplaySize,
                         frameRate: host.streamFrameRate,
                         videoBitrateKbps: host.videoBitrateKbps,
                         secondDisplaySize: host.secondDisplaySize)
        }
    }
}

private struct WindowGeometryConfigurator: UIViewRepresentable {
    let layout: PlankWindowSize
    let allowsResize: Bool
    let resetGeneration: Int

    func makeUIView(context: Context) -> GeometryView { GeometryView() }

    func updateUIView(_ view: GeometryView, context: Context) {
        view.configure(self)
    }

    final class GeometryView: UIView {
        private var settings: WindowGeometryConfigurator?
        private var observer: NSKeyValueObservation?
        private var gesture = PlankWindowSize.Gesture()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observer?.invalidate()
            if let settings { gesture.finish(layout: settings.layout) }
            guard let scene = window?.windowScene else { return }
            observer = scene.observe(\.effectiveGeometry) { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in self?.recordResize() }
            }
            requestSize(in: scene, restoreWidth: true)
        }

        func configure(_ next: WindowGeometryConfigurator) {
            let reset = settings?.resetGeneration != next.resetGeneration
            let changedLayout = settings?.layout != next.layout
            guard changedLayout || reset || settings?.allowsResize != next.allowsResize else { return }
            if let settings {
                if reset { gesture = .init() }
                else { gesture.finish(layout: settings.layout) }
            }
            settings = next
            guard let scene = window?.windowScene else { return }
            requestSize(in: scene, restoreWidth: changedLayout || reset)
        }

        private func recordResize() {
            guard let settings, settings.allowsResize, let scene = window?.windowScene else { return }
            let geometry = scene.effectiveGeometry
            gesture.observe(width: geometry.coordinateSpace.bounds.width,
                            interactive: geometry.isInteractivelyResizing, layout: settings.layout)
        }

        private func requestSize(in scene: UIWindowScene, restoreWidth: Bool) {
            guard let settings else { return }
            let preferences = UIWindowScene.GeometryPreferences.Vision()
            if restoreWidth {
                preferences.size = settings.layout.preferred()
                preferences.minimumSize = settings.layout.size(width: PlankWindowSize.widths.lowerBound)
                preferences.maximumSize = settings.layout.size(width: PlankWindowSize.widths.upperBound)
            }
            // The property is optional, so explicitly request the nonresizable case.
            preferences.resizingRestrictions = settings.allowsResize ? .uniform : UIWindowScene.ResizingRestrictions.none
            scene.requestGeometryUpdate(preferences) { error in
                NSLog("PLANK window geometry update failed: %@", error.localizedDescription)
            }
        }
    }
}
