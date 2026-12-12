import SwiftUI

struct HostBrowserView: View {
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var discovery = HostDiscovery()
    @StateObject private var monitor = PlankBookmarkMonitor()
    @StateObject private var wake = PlankRelayWake()
    @AppStorage(PlankRelayWake.enabledKey) private var wakeEnabled = false
    @State private var browserVisible = false
    @State private var selection: HostBookmark.ID?
    @State private var showingAddHost = false
    @State private var editingHost: HostBookmark?
    @State private var showingSettings = false

    private struct SignInForm: Hashable {
        let id: UUID
        let endpoint: String
    }

    private var selectedHost: HostBookmark? {
        store.hosts.first { $0.id == selection }
    }

    var body: some View {
        let visibleHosts = scenePhase == .active ? store.hosts : []
        NavigationSplitView {
            List(selection: $selection) {
                Section("Saved") {
                    if let warning = store.loadWarning {
                        Text(warning).font(.footnote).foregroundStyle(.orange)
                    }
                    if store.hosts.isEmpty {
                        ContentUnavailableView(
                            "No Workstations",
                            systemImage: "desktopcomputer",
                            description: Text("Add a workstation or choose one discovered nearby.")
                        )
                    } else {
                        ForEach(store.hosts) { host in
                            Label {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(host.name).lineLimit(1)
                                    PlankBookmarkStatusLabel(status: monitor[host])
                                        .font(.caption)
                                }
                            } icon: {
                                Image(systemName: "desktopcomputer")
                            }
                            .tag(host.id)
                            .contextMenu {
                                if let request = wakeAction(for: host) {
                                    Button("Wake PC", systemImage: "power", action: request)
                                        .disabled(wake.pendingID != nil)
                                }
                            }
                        }
                    }
                }

                if let message = discovery.resolutionError {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                    if !discovery.isSearching { Button("Retry Discovery") { updateDiscovery() } }
                }
                if !discovery.hosts.isEmpty {
                    Section("Nearby") {
                        ForEach(discovery.hosts) { host in
                            Button {
                                Task {
                                    if let target = await discovery.resolve(host) {
                                        selection = store.add(discoveredHost: target)
                                    }
                                }
                            } label: {
                                HStack {
                                    Label(host.serviceName, systemImage: "bonjour")
                                    if discovery.resolving == host { ProgressView() }
                                }
                            }
                            .disabled(discovery.resolving != nil)
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("PLANK")
            .alert(item: $wake.notice) { notice in
                Alert(title: Text(verbatim: notice.title), message: Text(verbatim: notice.message),
                      dismissButton: .default(Text("OK")))
            }
            .toolbar {
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("Settings", systemImage: "gear")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAddHost = true
                    } label: {
                        Label("Add Workstation", systemImage: "plus")
                    }
                }
            }
        } detail: {
            if let selectedHost {
                HostDetailView(host: selectedHost, store: store, client: client,
                               availability: monitor[selectedHost],
                               onWake: wakeAction(for: selectedHost), wakingID: wake.pendingID) {
                    editingHost = $0
                }
                .id(SignInForm(id: selectedHost.id, endpoint: selectedHost.endpoint))
            } else {
                ContentUnavailableView(
                    "Choose a Workstation",
                    systemImage: "visionpro",
                    description: Text("Connect to your PLANK host from a native visionOS window.")
                )
            }
        }
        .alert(item: $client.identityChange) { change in
            Alert(title: Text("Workstation identity changed"),
                  message: Text(change.message),
                  primaryButton: .cancel(),
                  secondaryButton: .destructive(Text("Trust New Key")) {
                      guard let host = selectedHost, host.id == client.activeHostID,
                            host.endpoint == change.endpoint else { return }
                      Task { await client.connect(to: host, approving: change) }
                  })
        }
        .sheet(isPresented: $showingAddHost) {
            AddHostView(store: store, client: client)
                .plankSettingsSheet()
        }
        .sheet(item: $editingHost) { host in
            AddHostView(store: store, client: client, host: host)
                .plankSettingsSheet()
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                SettingsView(client: client)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingSettings = false }
                        }
                    }
            }
            .plankSettingsSheet()
        }
        .task {
            browserVisible = true
            updateDiscovery()
        }
        .task(id: visibleHosts.map(\.endpoint)) {
            guard !Task.isCancelled else { return }
            guard !visibleHosts.isEmpty else { monitor.clear(); return }
            await monitor.watch(visibleHosts, probe: PlankHTTPClient.bookmarkStatus)
        }
        .onChange(of: selection) { previous, current in
            guard previous != current, previous == client.activeHostID else { return }
            switch client.phase {
            case .probing, .needsCredentials, .authenticating:
                client.reset()
            default: break
            }
        }
        .onChange(of: client.hasActiveDesktopSession) { _, _ in updateDiscovery() }
        .onChange(of: wakeEnabled) { _, enabled in
            if !enabled { wake.cancel() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { wake.cancel() }
        }
        .onDisappear {
            browserVisible = false
            wake.cancel()
            monitor.clear()
            discovery.stop()
        }
    }

    private func wakeAction(for host: HostBookmark) -> (() -> Void)? {
        guard scenePhase == .active, !client.isClosingSession,
              PlankRelayWake.target(host, status: monitor[host], enabled: wakeEnabled) != nil else { return nil }
        switch client.phase {
        case .idle, .failed:
            return { wake.request(host, store: store, monitor: monitor) }
        default:
            return nil
        }
    }

    private func updateDiscovery() {
        if !browserVisible || client.hasActiveDesktopSession {
            discovery.stop()
        } else {
            discovery.start()
        }
    }
}

struct PlankBookmarkStatusLabel: View {
    let status: PlankBookmarkStatus

    private var color: Color {
        switch status.state {
        case .checking, .offline: .secondary
        case .online: .green
        case .inSession, .identityChanged, .certificateError: .orange
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: status.state == .online || status.state == .inSession ? "circle.fill" : "circle")
                .font(.system(size: 8, weight: .semibold))
                .accessibilityHidden(true)
            Text(status.state.rawValue).layoutPriority(1)
            if let user = status.user {
                Text(verbatim: "· \(user)")
            }
        }
        .lineLimit(1)
        .foregroundStyle(color)
        .accessibilityElement(children: .combine)
    }
}
