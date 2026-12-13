import SwiftUI

struct SettingsView: View {
    @ObservedObject var client: PlankCoreClient
    @AppStorage("plank.vision.keyboardFunctionKeyMode") private var keyboardFunctionKeyMode = KeyboardFunctionKeyMode.pc.rawValue
    @AppStorage(PlankAudioPreferences.playOnHostKey) private var playAudioOnHost = true
    @AppStorage("plank.vision.timingCapture") private var timingCapture = false
#if PLANK_TABLET_RELAY
    @ObservedObject private var relayHandoff = PlankRelayHandoffInbox.shared
    @Environment(\.openURL) private var openURL
    private enum SetupLaunch { case idle, opening, requested, failed }
    @State private var setupLaunch = SetupLaunch.idle
#endif

    private var desktopSessionActive: Bool { client.hasActiveDesktopSession }

    private enum Page: String, CaseIterable {
        case general = "General"
        case network = "Network"
#if PLANK_TABLET_RELAY
        case tablet = "Tablet Relay"
#endif
#if PLANK_PENCIL_RELAY_RECEIVER
        case pencil = "Apple Pencil"
#endif
    }
    @State private var page: Page = .general

    var body: some View {
        PlankSettingsForm(title: "Settings", pages: Page.allCases, selection: $page) {
            switch page {
            case .general: general
            case .network: PlankNetworkFields()
#if PLANK_TABLET_RELAY
            case .tablet: tablet
#endif
#if PLANK_PENCIL_RELAY_RECEIVER
            case .pencil: PlankPencilRelaySettings(receiver: client.pencilRelay)
#endif
            }
        }
        .onChange(of: timingCapture) { _, enabled in
            PlankTimingCapture.shared.setEnabled(enabled)
        }
        .navigationTitle("Settings")
#if PLANK_TABLET_RELAY
        .onAppear { relayHandoff.reloadRegistry() }
        .onChange(of: relayHandoff.state) { setupLaunch = .idle }
#endif
    }

    @ViewBuilder private var general: some View {
        Section {
            PlankWakePreference()
        } header: { Text("Workstations") } footer: {
            Text("Show Wake PC on offline bookmarks. Requires a PLANK Relay with wake support.")
        }
        Section("Audio") {
            Toggle("Also play on workstation speakers", isOn: $playAudioOnHost)
                .accessibilityHint("Applies to the next connection.")
        }
        Section("Physical keyboard") {
            Picker("Keyboard type", selection: $keyboardFunctionKeyMode) {
                ForEach(KeyboardFunctionKeyMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
            .pickerStyle(.menu)
            .accessibilityHint(keyboardFunctionKeyMode == KeyboardFunctionKeyMode.appleExtended.rawValue ?
                "Apple F13 through F24 send their own key codes." :
                "The top-right keys act as Print Screen, Scroll Lock and Pause.")
        }
        Section {
            Toggle("Log video performance", isOn: $timingCapture)
        } header: { Text("Logging") } footer: {
            Text("Logs frame delivery, decoding and display times once a second for up to 15 minutes. No picture or sound is recorded.")
        }
        Section("About") {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
            LabeledContent("PLANK Vision", value: "\(version) (build \(build))")
            if let branch = Bundle.main.infoDictionary?["PLANKBuildBranch"] as? String,
               !branch.isEmpty, branch != "main" {
                LabeledContent("Branch", value: branch)
            }
        }
    }

#if PLANK_TABLET_RELAY
    @ViewBuilder private var tablet: some View {
        Section {
            if relayHandoff.registry.hasPickerChoices {
                Picker("Tablet Relay", selection: relaySelection) {
                    Text("Off").tag(PlankRelaySelection.off)
                    ForEach(relayHandoff.registry.relays, id: \.drawingIdentity) { relay in
                        Text(relayHandoff.registry.displayName(for: relay.drawingIdentity) ?? relay.name)
                            .tag(PlankRelaySelection.relay(relay.drawingIdentity))
                    }
                    if relayHandoff.registry.offersEarlierPairing {
                        Text("Earlier paired Relay").tag(PlankRelaySelection.earlierPairing)
                    }
                }
                .pickerStyle(.menu)
            }
            if let relay = relayHandoff.registry.activeRelay {
                Picker("Drawing connection", selection: Binding(
                    get: { relay.pendingTransport ?? relay.transport },
                    set: { relayHandoff.selectTransport($0, desktopSessionActive: desktopSessionActive) }
                )) {
                    ForEach(relay.availableTransports, id: \.rawValue) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                .pickerStyle(.menu)
            }
            Button("Open PLANK AVP Relay", systemImage: "arrow.up.forward.app") {
                setupLaunch = .opening
                openURL(RelaySetupLink.open) { accepted in
                    setupLaunch = accepted ? .requested : .failed
                }
            }
            .disabled(setupLaunch == .opening)
            .accessibilityIdentifier("open-relay-setup")
            switch setupLaunch {
            case .idle:
                if !relayHandoff.registry.hasPickerChoices {
                    Text("Select a relay and pair your tablet in PLANK AVP Relay.")
                        .foregroundStyle(.secondary)
                }
            case .opening:
                ProgressView("Opening PLANK AVP Relay…")
            case .requested:
                Text("Finish setup in PLANK AVP Relay. If its window isn’t visible, open it from Home View.")
            case .failed:
                Label("Couldn’t open PLANK AVP Relay. Check that it’s installed, then open it from Home View.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } footer: {
            if let relay = relayHandoff.registry.activeRelay {
                if relay.pendingTransport != nil {
                    Text("The connection will change after you disconnect.")
                } else if relay.transport == .automatic && relay.bluetoothIdentifier != nil && !relay.routes.isEmpty {
                    Text("Tries the network first, then Bluetooth.")
                }
            }
        }
        Section {
            let connected = client.tabletRelayLink == .connected &&
                relayHandoff.registration.pending == nil && relayHandoff.registry.selection != .off
            LabeledContent("Status") {
                if connected {
                    Image(systemName: "circle.fill").font(.caption2).foregroundStyle(.green).accessibilityHidden(true)
                }
                Text(relayStatus.title)
            }
            if !connected || relayHandoff.registry.pendingSelection != nil {
                Text(relayStatus.detail)
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if showsHandoffBanner {
                handoffBanner
            }
            DisclosureGroup("Connection details") {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Saved connection", value: relayHandoff.registry.activeRelay?.transport.title ?? "Network")
                    if desktopSessionActive { LabeledContent("Active connection", value: client.tabletRelayTransport ?? "Not connected") }
                    if desktopSessionActive && relayHandoff.registry.selection != .off {
                        Text(client.tabletRelayStatus)
                        Text(client.tabletPreflightSummary)
                    }
                    if let relay = relayHandoff.registry.activeRelay, relay.bluetoothIdentifier == nil {
                        Text("To add Bluetooth drawing, select this relay over Bluetooth in AVP Relay and refresh the connection in the PLANK tab.")
                    }
                    Text("The workstation connection still uses the headset’s network. Discovery, tablet setup and connection tests are in Relay Setup.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var relaySelection: Binding<PlankRelaySelection> {
        Binding(
            get: { relayHandoff.registry.pickerSelection },
            set: { selection in
                setupLaunch = .idle
                relayHandoff.select(selection, desktopSessionActive: desktopSessionActive)
                client.clearTabletRelayObservation()
            }
        )
    }

    private func name(for selection: PlankRelaySelection?) -> String? {
        switch selection {
        case let .relay(identity): relayHandoff.registry.displayName(for: identity)
        case .earlierPairing: "Earlier paired Relay"
        case .off, nil: nil
        }
    }

    private var relayStatus: PlankRelayStatus {
        let registry = relayHandoff.registry
        return PlankRelayStatus.make(
            selection: registry.selection,
            relayName: name(for: registry.selection),
            approvalPending: relayHandoff.registration.pending != nil,
            link: client.tabletRelayLink,
            deferredName: registry.pendingSelection.map { name(for: $0) ?? "Off" }
        )
    }

    private var showsHandoffBanner: Bool {
        switch relayHandoff.state {
        case .idle, .needsApproval: false
        default: true
        }
    }

    @ViewBuilder
    private var handoffBanner: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(relayHandoff.state.message)
                .font(.footnote)
            if case .ready = relayHandoff.state {
                EmptyView()
            } else if case .migrationConflict = relayHandoff.state {
                EmptyView()
            } else {
                Button("Dismiss") { relayHandoff.dismiss() }
                    .buttonStyle(.borderless)
            }
        }
    }
#endif
}
