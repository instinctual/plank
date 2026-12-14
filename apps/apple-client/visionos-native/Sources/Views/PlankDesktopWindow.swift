import Combine
import SwiftUI
import UIKit

/// The window belongs to the user. Media and input belong only to a live session.
struct PlankDesktopWindow: View {
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    let bookmarkID: UUID
    @EnvironmentObject private var sessions: PlankVisionSessions
    @State private var adjustment = PlankWindowAdjustment.inactive
    let browserOpen: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismissWindow) private var dismissWindow

    private var liveID: UUID? { client.liveBookmarkID }

    var body: some View {
        let id = bookmarkID
        ZStack {
            if let host = store.hosts.first(where: { $0.id == id }) {
                desktop(for: host)
            } else {
                disconnected(host: nil)
            }
        }
        .persistentSystemOverlays(adjustment.systemOverlays)
        .onChange(of: liveID, initial: true) { _, id in
            // Never persist a login or begin a connection during scene restoration.
            adjustment = id == nil ? .disconnected : .inactive
            if id == nil { sessions.resign(bookmarkID) }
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
            sessions.resign(bookmarkID)
            adjustment = .inactive
            // A user closing the window must release the Host. Replacing the
            // live content with the reconnect controls must not close it twice.
            if client.hasActiveDesktopSession { client.disconnectSession() }
        }
    }

    private func updateActivity(_ phase: ScenePhase, unlocked: Bool) {
        if adjustment.isAdjusting && (phase == .background || !unlocked) { adjustment = .inactive }
        if !unlocked || phase == .background { client.setTabletActive(false) }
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
            if liveID == host.id, let request = client.takeoverRequest {
                PlankTakeoverPrompt(request: request) {
                    guard client.takeoverRequest === request else { return }
                    client.disconnectSession()
                    if browserOpen { dismissWindow(id: "plank-desktop", value: bookmarkID) }
                }
            } else if liveID == host.id {
                RemoteDesktopView(host: host, client: client, adjustment: $adjustment)
                    .id(host.id)
            } else {
                disconnected(host: host)
            }
        }
        .frame(minWidth: minimum.width, maxWidth: maximum.width,
               minHeight: minimum.height, maxHeight: maximum.height)
        .background {
            WindowGeometryConfigurator(
                layout: layout, request: liveID == host.id ? adjustment.resizeRequest : nil
            ) { id, failed in
                adjustment.finishResize(id, failed: failed)
            }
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
                    Button("Reconnect") {
                        client.resumeDesktop(for: host)
                        sessions.activate(host.id)
                    }
                        .buttonStyle(.borderedProminent)
                }
                if browserOpen {
                    Button("Close Window") { dismissWindow(id: "plank-desktop", value: bookmarkID) }
                }
            }
            // visionOS requires the system close control for the last window.
            if !browserOpen {
                Label("Use the close button below the window.", systemImage: "xmark.circle")
                    .font(.callout).foregroundStyle(.secondary)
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
    let request: UUID?
    let endRequest: (UUID, Bool) -> Void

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
                // Sample a fast drag before a later update can replace its
                // interactive geometry. SwiftUI state changes are deferred.
                if Thread.isMainThread {
                    MainActor.assumeIsolated { self?.recordResize() }
                } else {
                    DispatchQueue.main.async { [weak self] in self?.recordResize() }
                }
            }
            requestSize(in: scene, restoreWidth: true)
        }

        func configure(_ next: WindowGeometryConfigurator) {
            let changedLayout = settings?.layout != next.layout
            guard changedLayout || settings?.request != next.request else { return }
            if let settings { gesture.finish(layout: settings.layout) }
            settings = next
            guard let scene = window?.windowScene else { return }
            requestSize(in: scene, restoreWidth: changedLayout)
        }

        private func recordResize() {
            guard let settings, let request = settings.request, let scene = window?.windowScene else { return }
            let geometry = scene.effectiveGeometry
            if gesture.observe(width: geometry.coordinateSpace.bounds.width,
                               interactive: geometry.isInteractivelyResizing, layout: settings.layout) {
                DispatchQueue.main.async { [weak self] in self?.finish(request) }
            }
        }

        private func finish(_ request: UUID, failed: Bool = false) {
            guard let settings, settings.request == request else { return }
            settings.endRequest(request, failed)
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
            let request = settings.request
            preferences.resizingRestrictions = request != nil ? .uniform : UIWindowScene.ResizingRestrictions.none
            scene.requestGeometryUpdate(preferences) { [weak self] error in
                NSLog("PLANK window geometry update failed: %@", error.localizedDescription)
                if let request {
                    DispatchQueue.main.async { [weak self] in self?.finish(request, failed: true) }
                }
            }
        }
    }
}
