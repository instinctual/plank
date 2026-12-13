import SwiftUI

@main
struct PlankVisionApp: App {
    @StateObject private var store = HostStore(onRemove: { PlankWindowSize.forgetBookmark($0) })
    @StateObject private var client = PlankCoreClient()
    @StateObject private var controlWindows = PlankSessionControlWindows()
    @State private var adjustment = PlankWindowAdjustment.inactive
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
    private var desktopSessionActive: Bool { client.hasActiveDesktopSession }
#endif

    var body: some Scene {
        // There is one workstation browser. Reopening it must reveal that
        // browser instead of creating another owner of its local UI state.
        Window("PLANK", id: "plank-browser") {
            HostBrowserView(store: store, client: client)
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

        // Show Desktop reveals this single window for either Host layout.
        Window("PLANK Desktop", id: "plank-desktop") {
            PlankDesktopWindow(store: store, client: client, adjustment: $adjustment, browserOpen: browserOpen)
                .environmentObject(controlWindows)
#if PLANK_TABLET_RELAY
            // The bookmark window can close while streaming. Keep the same
            // session boundary in force if a proof is still running.
            .onChange(of: desktopSessionActive) { _, active in
                if !browserOpen { relayHandoff.desktopSessionChanged(active) }
            }
            .onOpenURL { relayHandoff.receive($0, desktopSessionActive: desktopSessionActive) }
#endif
        }
        .defaultSize(width: PlankWindowSize.defaultWidth, height: 720)
        .windowStyle(.plain)
        .persistentSystemOverlays(adjustment.systemOverlays)
        // Let visionOS restore the scene and offer Lock in Place.
        .defaultLaunchBehavior(.suppressed)

        // A single movable viewer of the existing session counters. It never
        // creates a stream, restores a previous connection or owns input.
        Window("Performance", id: PlankSessionToolbar.performanceWindowID) {
            PlankPerformanceWindow(client: client, metrics: client.toolbarMetrics,
                                   controlWindows: controlWindows)
        }
        .windowResizability(.contentSize)
        .defaultWindowPlacement { _, context in
            if let desktop = context.windows.first(where: { $0.id == "plank-desktop" }) {
                WindowPlacement(.trailing(desktop))
            } else {
                WindowPlacement()
            }
        }
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}
