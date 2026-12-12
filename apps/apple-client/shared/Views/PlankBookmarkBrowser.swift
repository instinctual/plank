import SwiftUI

private extension EnvironmentValues {
    @Entry var pendingBookmarkRemoval: Binding<HostBookmark?>?
}

/// One monitor and one outstanding wake request per visible browser. Rows,
/// context menus and the detail pane all use the same endpoint observations.
private struct PlankBookmarkBrowser: ViewModifier {
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    @Binding var selection: UUID?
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
            .onChange(of: store.hosts) { _, saved in
                wake.bookmarksChanged(saved)
                if let selection, !saved.contains(where: { $0.id == selection }) { self.selection = nil }
            }
            .task(id: hosts.map(\.endpoint)) {
                guard !Task.isCancelled else { return }
                guard !hosts.isEmpty else { monitor.clear(); return }
                await monitor.watch(hosts, probe: PlankHTTPClient.bookmarkStatus)
            }
            .onChange(of: enabled && scenePhase != .background && client.canRequestWake) { _, available in
                if !available { wake.cancel() }
            }
            .onDisappear {
                wake.cancel()
                monitor.clear()
            }
            // Stay visible after a context menu closes and keep wake feedback
            // separate from the browser's security prompt.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let feedback = wake.feedback {
                    PlankWakeFeedback(feedback: feedback, status: monitor[feedback.host]) {
                        wake.dismiss(feedback.id)
                    }
                    .transition(.opacity)
                }
            }
            .plankBookmarkRemoval(store: store, client: client)
    }
}

// The browser and the edit sheet each present their own confirmation. The
// action stays attached to the original bookmark when a row menu closes.
private struct PlankBookmarkRemoval: ViewModifier {
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    let didRemove: () -> Void
    @State private var removing: HostBookmark?

    func body(content: Content) -> some View {
        content
            .environment(\.pendingBookmarkRemoval, $removing)
            .confirmationDialog("Remove Bookmark?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing) { host in
                Button("Remove Bookmark", role: .destructive) {
                    guard client.sessionPolicy(for: host).allowsRemoval,
                          store.remove(host, protecting: client.liveBookmarkID) else { return }
                    client.invalidateBookmark(host)
                    didRemove()
                }
                .disabled(!client.sessionPolicy(for: host).allowsRemoval)
                Button("Cancel", role: .cancel) {}
            } message: { host in
                Text("Remove “\(host.name)” (\(host.endpoint)) from this device? Other bookmarks and the workstation are unaffected.")
            }
    }
}

extension View {
    func plankBookmarkBrowser(store: HostStore, client: PlankCoreClient, selection: Binding<UUID?>) -> some View {
        modifier(PlankBookmarkBrowser(store: store, client: client, selection: selection))
    }

    func plankBookmarkRemoval(store: HostStore, client: PlankCoreClient,
                              didRemove: @escaping () -> Void = {}) -> some View {
        modifier(PlankBookmarkRemoval(store: store, client: client, didRemove: didRemove))
    }
}

private struct PlankWakeFeedback: View {
    let feedback: PlankRelayWake.Feedback
    let status: PlankBookmarkStatus
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            switch feedback.state {
            case .sending: ProgressView().controlSize(.small)
            case .accepted: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .failed: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            Text(verbatim: feedback.message(status: status))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if feedback.state != .sending {
                Button("Dismiss", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .background(.regularMaterial)
        .task(id: feedback.id) {
            guard let delay = feedback.autoDismissAfter else { return }
            do { try await Task.sleep(for: delay) } catch { return }
            withAnimation(.easeOut(duration: 0.25)) { dismiss() }
        }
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

struct PlankAddBookmarkButton: View {
    @Binding var isPresented: Bool

    var body: some View {
        Button("Add Bookmark", systemImage: "plus") { isPresented = true }
#if os(macOS)
            .help("Add Bookmark")
#endif
    }
}

/// Present the confirmation on the browser, never on a transient menu item.
struct PlankBookmarkActions: View {
    let host: HostBookmark
    var menu = false
    var editDisabled = false
    let edit: () -> Void

    var body: some View {
        if menu {
            buttons
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { buttons }.fixedSize(horizontal: true, vertical: false)
                VStack(spacing: 12) { buttons }
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        PlankWakeButton(host: host)
        PlankBookmarkManagement(host: host, editDisabled: editDisabled, edit: edit)
    }
}

struct PlankBookmarkManagement: View {
    let host: HostBookmark
    var editDisabled = false
    let edit: () -> Void

    var body: some View {
        Button("Edit Bookmark", systemImage: "pencil", action: edit)
            .disabled(editDisabled)
        PlankRemoveBookmarkButton(host: host)
    }
}

struct PlankRemoveBookmarkButton: View {
    let host: HostBookmark
    @EnvironmentObject private var client: PlankCoreClient
    @Environment(\.pendingBookmarkRemoval) private var pendingRemoval

    var body: some View {
        Button("Remove Bookmark", systemImage: "trash", role: .destructive) {
            pendingRemoval?.wrappedValue = host
        }
        .disabled(pendingRemoval == nil || !client.sessionPolicy(for: host).allowsRemoval)
    }
}

struct PlankWakeButton: View {
    let host: HostBookmark
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var store: HostStore
    @EnvironmentObject private var client: PlankCoreClient
    @EnvironmentObject private var monitor: PlankBookmarkMonitor
    @EnvironmentObject private var wake: PlankRelayWake
    @AppStorage(PlankRelayWake.enabledKey) private var enabled = false

    var body: some View {
        if scenePhase == .active && client.canRequestWake,
           PlankRelayWake.target(host, status: monitor[host], enabled: enabled) != nil {
            Button(wake.pendingID == host.id ? "Sending…" : "Wake PC", systemImage: "power") {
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
