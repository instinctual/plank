// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RelaySetupKit

@main
struct AVPRelayApp: App {
    var body: some Scene {
        // Approval must return to the same selected relay and coordinator.
        Window("PLANK AVP Relay", id: "relay-setup") {
            AVPRelayView()
                .handlesExternalEvents(preferring: [DrawingAppLinks.setup + ":"], allowing: ["*"])
        }
        .defaultSize(width: 820, height: 760)
    }
}
