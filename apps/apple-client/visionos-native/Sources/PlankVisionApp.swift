import SwiftUI
import Combine

/// Each bookmark owns its stream, sign-in and playback state. The browser
/// and inspector windows never create another stream for an open bookmark.
@MainActor
final class PlankVisionSessions: ObservableObject {
    private struct Entry {
        let client: PlankCoreClient
        let controls: PlankSessionControlWindows
        let observation: AnyCancellable
    }
    private var entries: [UUID: Entry] = [:]
    let idle = PlankCoreClient()
    @Published private var desktops = PlankDesktopSelection()
    var selected: UUID? { desktops.selected }
    var live: Set<UUID> { desktops.live }

    func client(_ id: UUID) -> PlankCoreClient {
        if let current = entries[id] { return current.client }
        let client = PlankCoreClient()
        let observer = client.$phase.map { phase in
            switch phase {
            case .startingSession, .streaming: true
            default: false
            }
        }.removeDuplicates().sink { [weak self] _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        entries[id] = Entry(client: client, controls: PlankSessionControlWindows(), observation: observer)
        return client
    }

    func controls(_ id: UUID) -> PlankSessionControlWindows {
        _ = client(id)
        return entries[id]!.controls
    }

    private func refresh() {
        let active = Set(entries.compactMap { $0.value.client.hasActiveDesktopSession ? $0.key : nil })
        if live != active { changeSelection { $0.update(active) } }
    }

    func prune(_ hosts: [HostBookmark]) {
        let retained = Set(hosts.map(\.id))
        for id in Array(entries.keys) where !retained.contains(id) {
            resign(id)
            _ = entries.removeValue(forKey: id)?.client.reset()
        }
        refresh()
    }

    private func changeSelection(_ change: (inout PlankDesktopSelection) -> Void) {
        var next = desktops
        change(&next)
        guard next != desktops else { return }
        if let old = selected, old != next.selected { entries[old]?.client.setTabletActive(false) }
        // Selection alone never authorizes input. The visible, unlocked
        // desktop must confirm activity after its scene has opened.
        desktops = next
    }

    func activate(_ id: UUID) {
        refresh() // The sign-in completion can precede Combine's phase callback.
        changeSelection { $0.activate(id) }
    }

    func resign(_ id: UUID) {
        changeSelection { $0.resign(id) }
    }
}

@main
struct PlankVisionApp: App {
    @StateObject private var store = HostStore(onRemove: { PlankWindowSize.forgetBookmark($0) })
    @StateObject private var sessions = PlankVisionSessions()
    @State private var browserOpen = false
#if PLANK_TABLET_RELAY
    // Both windows share a single owner for tablet registration.
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var relayHandoff = PlankRelayHandoffInbox.shared
#endif

    init() {
        // Builds before the keyboard-type selector always applied the Apple
        // extended-keyboard convention. Migrate existing installs once so a
        // paired Windows keyboard starts with literal PC key meanings.
        let defaults = UserDefaults.standard
        let migrationKey = "plank.vision.keyboardTypeDefaultVersion"
        if defaults.integer(forKey: migrationKey) < 1 {
            defaults.set(
                KeyboardFunctionKeyMode.pc.rawValue,
                forKey: "plank.vision.keyboardFunctionKeyMode"
            )
            defaults.set(1, forKey: migrationKey)
        }

#if PLANK_TABLET_RELAY
        // Identity-indexed Relay approvals (contract 10.9). Additive and
        // rollback-safe: it only re-indexes 32-byte values already in the
        // Keychain, never deletes or overwrites an approval, and writes nothing
        // when two legacy accounts disagree.
        let identityMigrationKey = PlankDrawingDefaultsKeys.migrationVersion
        if defaults.integer(forKey: identityMigrationKey) < 1 {
            PlankRelayKeys.migrateDrawingIdentityIndex()
        }
#endif
    }

#if PLANK_TABLET_RELAY
    private var desktopSessionActive: Bool { !sessions.live.isEmpty }
#endif

    var body: some Scene {
        // There is one workstation browser. Reopening it must reveal that
        // browser instead of creating another owner of its local UI state.
        Window("PLANK", id: "plank-browser") {
            HostBrowserView(store: store, sessions: sessions)
                .environmentObject(sessions)
                .onChange(of: store.hosts) { _, hosts in sessions.prune(hosts) }
                .onAppear { browserOpen = true }
                .onDisappear { browserOpen = false }
#if PLANK_TABLET_RELAY
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    for await _ in DrawingRegistrationReceipt.changes() {
                        guard !Task.isCancelled else { break }
                        relayHandoff.synchronizeRegistration(desktopSessionActive: desktopSessionActive)
                    }
                }
                .onOpenURL { relayHandoff.receive($0, desktopSessionActive: desktopSessionActive) }
                .onChange(of: desktopSessionActive, initial: true) { _, active in
                    // Honour the offer made while a session was running. The
                    // deferred link is re-evaluated, never replayed as input,
                    // and a deferred picker change is applied.
                    relayHandoff.desktopSessionChanged(active)
                }
                .handlesExternalEvents(preferring: [DrawingAppLinks.vision + ":"], allowing: ["*"])
#endif
        }
        .defaultSize(width: 980, height: 700)
        .defaultLaunchBehavior(.presented)

        WindowGroup("PLANK Desktop", id: "plank-desktop", for: UUID.self) { $id in
            if let id {
                PlankDesktopWindow(store: store, client: sessions.client(id), bookmarkID: id, browserOpen: browserOpen)
                    .environmentObject(sessions)
                    .environmentObject(sessions.controls(id))
#if PLANK_TABLET_RELAY
                    .onChange(of: desktopSessionActive) { _, active in
                        if !browserOpen { relayHandoff.desktopSessionChanged(active) }
                    }
                    .onOpenURL { relayHandoff.receive($0, desktopSessionActive: desktopSessionActive) }
#endif
            }
        }
        .defaultSize(width: PlankWindowSize.defaultWidth, height: 720)
        .windowStyle(.plain)
        .defaultLaunchBehavior(.suppressed)

        WindowGroup("Performance", id: PlankSessionToolbar.performanceWindowID, for: UUID.self) { $id in
            if let id {
                let client = sessions.client(id)
                PlankPerformanceWindow(client: client, metrics: client.toolbarMetrics,
                                       controlWindows: sessions.controls(id), bookmarkID: id)
            }
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
