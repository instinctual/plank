import SwiftUI

struct HostBrowserView: View {
    @ObservedObject var store: HostStore
    @ObservedObject var sessions: PlankVisionSessions
    private var client: PlankCoreClient { selection.map { sessions.client($0) } ?? sessions.idle }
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
                            description: Text("Use the + button to add a workstation by hostname or IP address.")
                        )
                    } else {
                        ForEach(store.hosts) { host in
                            PlankBookmarkRow(host: host)
                                .badge(sessions.live.contains(host.id) ? Text("Live") : nil)
                                .tag(host.id)
                                .contextMenu {
                                    PlankBookmarkActions(host: host, menu: true) { editingHost = host }
                                        .environmentObject(sessions.client(host.id))
                                }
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
        .plankBookmarkBrowser(store: store, client: client, selection: $selection,
                              owner: { sessions.client($0.id) })
        .onChange(of: selection) { old, _ in
            if let host = store.hosts.first(where: { $0.id == old }) {
                sessions.client(host.id).cancelPendingSignIn(for: host)
            }
        }
        .plankHostIdentity(client, selection: selectedHost)
        .sheet(isPresented: $showingAddHost) {
            AddHostView(store: store, client: client)
                .plankSettingsSheet()
        }
        .sheet(item: $editingHost) { host in
            AddHostView(store: store, client: sessions.client(host.id), host: host)
                .plankSettingsSheet()
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                SettingsView(client: sessions.selected.map { sessions.client($0) } ?? client)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingSettings = false }
                        }
                    }
            }
            .plankSettingsSheet()
        }
    }
}
