// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct PlankConnectionProgress: View {
    @ObservedObject var client: PlankCoreClient

    var body: some View {
#if PLANK_TABLET_RELAY
        if let status = client.tabletConnectionCheck {
            VStack(spacing: 12) {
                ProgressView(status.title)
                Text(status.guidance)
                    .font(.callout).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Continue without Wacom") { client.skipTabletCheck() }
                    .buttonStyle(.bordered)
                Button("Cancel", role: .cancel) { client.reset() }
            }
        } else {
            ProgressView("Contacting workstation…")
        }
#else
        ProgressView("Contacting workstation…")
#endif
    }
}

#if PLANK_TABLET_RELAY
private extension PlankTabletAvailability {
    var title: String {
        switch self {
        case .unreachable: "Looking for the tablet relay…"
        case .busy: "Wacom is in use"
        case .sleeping: "Waiting for your Wacom…"
        case .waking: "Connecting your Wacom…"
        case .noTablet: "Waiting for a tablet…"
        default: "Checking your Wacom…"
        }
    }

    var guidance: String {
        switch self {
        case .sleeping: "Your tablet is paired but offline. Turn it on or wake it. Sign-in will open automatically."
        case .busy: "Leave the Tablet tab in Relay Setup or disconnect the other drawing session. PLANK will keep checking."
        case .unreachable: "Check that the relay is on and within reach. PLANK will keep trying."
        case .noTablet: "Connect a USB tablet or select a paired tablet in Relay Setup. PLANK will keep checking."
        default: "Sign-in will open automatically when the tablet connects."
        }
    }
}

struct PlankTabletRetryButton: View {
    @ObservedObject var client: PlankCoreClient

    var body: some View {
        if client.checkingTabletAgain {
            ProgressView("Checking Wacom…")
        } else if client.canCheckTabletAgain {
            Button(action: client.checkTabletAgain) {
                Label(client.tabletConnectAction, systemImage: "pencil.tip")
            }
            .accessibilityIdentifier("plank.tablet.checkAgain")
        }
    }
}
#endif
