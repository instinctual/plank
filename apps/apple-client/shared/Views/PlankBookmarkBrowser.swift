import SwiftUI

/// One monitor and one outstanding wake request per visible browser. Rows,
/// context menus and the detail pane all use the same endpoint observations.
private struct PlankBookmarkBrowser: ViewModifier {
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var monitor = PlankBookmarkMonitor()
    @StateObject private var wake = PlankRelayWake()
    @AppStorage(PlankRelayWake.enabledKey) private var enabled = false

    func body(content: Content) -> some View {
        let hosts = scenePhase == .active ? store.hosts : []
        content
            .environmentObject(store)
            .environmentObject(client)
            .environmentObject(monitor)
            .environmentObject(wake)
            .task(id: hosts.map(\.endpoint)) {
                guard !Task.isCancelled else { return }
                guard !hosts.isEmpty else { monitor.clear(); return }
                await monitor.watch(hosts, probe: PlankHTTPClient.bookmarkStatus)
            }
            .onChange(of: enabled && scenePhase == .active && client.canRequestWake) { _, available in
                if !available { wake.cancel() }
            }
            .onDisappear {
                wake.cancel()
                monitor.clear()
            }
            .alert(item: $wake.notice) { notice in
                Alert(title: Text(verbatim: notice.title), message: Text(verbatim: notice.message),
                      dismissButton: .default(Text("OK")))
            }
    }
}

extension View {
    func plankBookmarkBrowser(store: HostStore, client: PlankCoreClient) -> some View {
        modifier(PlankBookmarkBrowser(store: store, client: client))
    }
}

private extension PlankCoreClient {
    var canRequestWake: Bool {
        guard !isClosingSession else { return false }
        switch phase {
        case .idle, .failed: return true
        default: return false
        }
    }
}

struct PlankWakePreference: View {
    @AppStorage(PlankRelayWake.enabledKey) private var enabled = false

    var body: some View {
        Toggle("Wake PC", isOn: $enabled)
    }
}

struct PlankWakeButton: View {
    let host: HostBookmark
    var menu = false
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var client: PlankCoreClient
    @EnvironmentObject private var monitor: PlankBookmarkMonitor
    @EnvironmentObject private var wake: PlankRelayWake
    @AppStorage(PlankRelayWake.enabledKey) private var enabled = false

    var body: some View {
        if !menu && wake.pendingID == host.id {
            ProgressView("Requesting wake…")
        } else if scenePhase == .active && client.canRequestWake,
                  PlankRelayWake.target(host, status: monitor[host], enabled: enabled) != nil {
            Button("Wake PC", systemImage: "power") {
                guard scenePhase == .active, client.canRequestWake else { return }
                wake.request(host, store: store, monitor: monitor)
            }
            .disabled(wake.pendingID != nil)
        }
    }
}

struct PlankBookmarkRow: View {
    let host: HostBookmark
#if os(iOS)
    @EnvironmentObject private var monitor: PlankBookmarkMonitor
#endif

    var body: some View {
#if os(iOS)
        // A menu picker displays one line for each workstation.
        Text(verbatim: "\(host.name) · \(monitor[host].state.rawValue)")
#else
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(host.name).lineLimit(1)
                PlankBookmarkStatusLabel(host: host).font(.caption)
            }
        } icon: {
            Image(systemName: "desktopcomputer")
        }
#endif
    }
}

struct PlankBookmarkStatusLabel: View {
    let host: HostBookmark
    var showVersion = false
    @EnvironmentObject private var monitor: PlankBookmarkMonitor

    private var color: Color {
        switch monitor[host].state {
        case .checking, .offline: .secondary
        case .online: .green
        case .inSession, .identityChanged, .certificateError: .orange
        }
    }

    var body: some View {
        let status = monitor[host]
        HStack(spacing: 6) {
            Image(systemName: status.state == .online || status.state == .inSession ? "circle.fill" : "circle")
                .font(.system(size: 8, weight: .semibold))
                .accessibilityHidden(true)
            Text(status.state.rawValue).layoutPriority(1)
            if let user = status.user {
                Text(verbatim: "· \(user)")
            }
            if showVersion, let version = status.version {
                Text(verbatim: "Host \(version)").foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
    }
}
