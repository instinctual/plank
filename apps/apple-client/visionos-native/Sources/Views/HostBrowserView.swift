import SwiftUI

struct HostBrowserView: View {
    @ObservedObject var store: HostStore
    @ObservedObject var client: PlankCoreClient
    @StateObject private var discovery = HostDiscovery()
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
        NavigationSplitView {
            List(selection: $selection) {
                Section("Saved") {
                    if let warning = store.loadWarning {
                        Text(warning).font(.footnote).foregroundStyle(.orange)
                    }
                    if store.hosts.isEmpty {
                        ContentUnavailableView(
                            "No Bookmarks",
                            systemImage: "desktopcomputer",
                            description: Text("Add a bookmark or choose a nearby workstation.")
                        )
                    } else {
                        ForEach(store.hosts) { host in
                            PlankBookmarkRow(host: host)
                                .tag(host.id)
                                .contextMenu {
                                    PlankBookmarkActions(host: host, menu: true) { editingHost = host }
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
            .toolbar {
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("Settings", systemImage: "gear")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    PlankAddBookmarkButton(isPresented: $showingAddHost)
                }
            }
        } detail: {
            if let selectedHost {
                HostDetailView(host: selectedHost, store: store, client: client) {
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
        .plankBookmarkBrowser(store: store, client: client, selection: $selection)
        .plankHostIdentity(client, selection: selectedHost)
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
#if PLANK_TABLET_RELAY
            .modifier(PlankRelayApprovalPresenter())
#endif
        }
#if PLANK_TABLET_RELAY
        .modifier(PlankRelayApprovalPresenter(enabled: !showingSettings && !showingAddHost && editingHost == nil))
#endif
        .task {
            browserVisible = true
            updateDiscovery()
        }
        .onChange(of: client.hasActiveDesktopSession) { _, _ in updateDiscovery() }
        .onDisappear {
            browserVisible = false
            discovery.stop()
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
