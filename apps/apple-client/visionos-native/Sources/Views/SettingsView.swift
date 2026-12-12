import SwiftUI

struct SettingsView: View {
    @ObservedObject var client: PlankCoreClient
    @AppStorage("plank.vision.showStatistics") private var showStatistics = false
    @AppStorage("plank.vision.debugPrefer96Hz") private var debugPrefer96Hz = false
    @AppStorage("plank.vision.keyboardFunctionKeyMode") private var keyboardFunctionKeyMode = KeyboardFunctionKeyMode.pc.rawValue
    @AppStorage(PlankAudioPreferences.playOnHostKey) private var playAudioOnHost = true
    @AppStorage(PlankVisionNetwork.automaticKey) private var automaticMTU = true
    @AppStorage(PlankVisionNetwork.manualKey) private var manualPayload = PlankVisionNetwork.manualDefault
    @AppStorage("plank.vision.timingCapture") private var timingCapture = false
#if PLANK_TABLET_RELAY
    @ObservedObject private var relayHandoff = PlankRelayHandoffInbox.shared
    @Environment(\.openURL) private var openURL
    @State private var setupOpenFailed = false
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
        case diagnostics = "Diagnostics"
    }
    @State private var page: Page = .general

    var body: some View {
        VStack(spacing: 8) {
            Picker("Settings", selection: $page) {
                ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 26)
            Form {
                switch page {
                case .general: general
                case .network: network
#if PLANK_TABLET_RELAY
                case .tablet: tablet
#endif
#if PLANK_PENCIL_RELAY_RECEIVER
                case .pencil: PlankPencilRelaySettings(receiver: client.pencilRelay)
#endif
                case .diagnostics: diagnostics
                }
            }
            .id(page)
        }
        .onChange(of: timingCapture) { _, enabled in
            PlankTimingCapture.shared.setEnabled(enabled)
        }
        .navigationTitle("Settings")
        .frame(minWidth: 740, idealWidth: 800, minHeight: 510, idealHeight: 610)
#if PLANK_TABLET_RELAY
        .onAppear { relayHandoff.reloadRegistry() }
#endif
    }

    @ViewBuilder private var general: some View {
        Section {
            Toggle("Also play on workstation speakers", isOn: $playAudioOnHost)
        } header: { Text("Audio") } footer: {
            Text("Applies to the next connection. Adjust headset volume in Session controls.")
        }
        Section {
            Picker("Keyboard type", selection: $keyboardFunctionKeyMode) {
                ForEach(KeyboardFunctionKeyMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }.pickerStyle(.menu)
        } header: { Text("Physical keyboard") } footer: {
            Text(keyboardFunctionKeyMode == KeyboardFunctionKeyMode.appleExtended.rawValue ?
                 "Apple F13 through F24 send their own key codes." :
                 "The top-right keys act as Print Screen, Scroll Lock and Pause.")
        }
        Section("About") {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
            let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
            LabeledContent("PLANK Vision", value: "\(version) (\(build))")
            if let branch = Bundle.main.infoDictionary?["PLANKBuildBranch"] as? String,
               !branch.isEmpty, branch != "main" {
                LabeledContent("Branch", value: branch)
            }
        }
    }

    private var network: some View {
        Section {
            Toggle("Determine QUIC MTU automatically", isOn: $automaticMTU)
            if !automaticMTU {
                LabeledContent("Maximum QUIC UDP payload") {
                    TextField("Bytes", text: $manualPayload)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 120)
                        .accessibilityLabel("Maximum QUIC UDP payload in bytes")
                    Text("bytes")
                }
                if PlankVisionNetwork.manualPayload(manualPayload) == nil {
                    Text(PlankVisionNetwork.manualHint).foregroundStyle(.orange)
                }
            }
        } header: { Text("Packet size") } footer: {
            Text(automaticMTU
                 ? "PLANK checks the active network interface each time you connect."
                 : "Enter the payload without IP or UDP headers. PLANK reserves 20 bytes of headroom.")
        }
    }

    @ViewBuilder private var diagnostics: some View {
        Section {
            Toggle("Show video decoding statistics", isOn: $showStatistics)
            if showStatistics {
                Toggle("Request 96 Hz timing for 24/48 fps (test)", isOn: $debugPrefer96Hz)
            }
        } header: { Text("Desktop overlay") } footer: {
            Text("Displays the active decoder, frame counts and presentation timing. visionOS chooses the final refresh rate.")
        }
        Section {
            Toggle("Record video timing capture", isOn: $timingCapture)
        } header: { Text("Session log") } footer: {
            Text("Logs frame sizes, arrival, decode and presentation times once a second for up to 15 minutes. No picture or sound is recorded.")
        }
    }

#if PLANK_TABLET_RELAY
    @ViewBuilder private var tablet: some View {
        Section {
            Picker("Tablet Relay", selection: relaySelection) {
                Text("Off").tag(RelayChoice.off.tag)
                ForEach(relayHandoff.registry.relays, id: \.drawingIdentity) { relay in
                    Text(relayHandoff.registry.displayName(for: relay.drawingIdentity) ?? relay.name)
                        .tag(RelayChoice.relay(relay.drawingIdentity).tag)
                }
                if showsEarlierPairing {
                    Text("Earlier paired Relay").tag(RelayChoice.earlierPairing.tag)
                }
                Text("Set up a Relay…").tag(RelayChoice.setUp.tag)
            }
            .pickerStyle(.menu)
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
            if setupOpenFailed {
                Label("Relay Setup could not be opened. Install PLANK AVP Relay Setup on this headset, then choose Set up a Relay… again.",
                      systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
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
                        Text("To add Bluetooth drawing, open this Relay over Bluetooth in Relay Setup and choose Use in PLANK.")
                    }
                    Text("The workstation connection still uses the headset’s network. Discovery, tablet setup and connection tests are in Relay Setup.")
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }

    private enum RelayChoice: Equatable {
        case off, earlierPairing, setUp
        case relay(String)

        var tag: String {
            switch self {
            case .off: "off"
            case .earlierPairing: "earlier"
            case .setUp: "setup"
            case let .relay(identity): "relay:" + identity
            }
        }

        init(_ selection: PlankRelaySelection) {
            switch selection {
            case .off: self = .off
            case .earlierPairing: self = .earlierPairing
            case let .relay(identity): self = .relay(identity)
            }
        }

        init?(tag: String) {
            switch tag {
            case "off": self = .off
            case "earlier": self = .earlierPairing
            case "setup": self = .setUp
            default:
                guard tag.hasPrefix("relay:") else { return nil }
                self = .relay(String(tag.dropFirst("relay:".count)))
            }
        }

        var selection: PlankRelaySelection? {
            switch self {
            case .off: .off
            case .earlierPairing: .earlierPairing
            case let .relay(identity): .relay(identity)
            case .setUp: nil
            }
        }
    }

    /// Shows the choice the user made; a change made during a desktop
    /// session is applied after disconnect and the status says so.
    private var relaySelection: Binding<String> {
        Binding(
            get: {
                RelayChoice(relayHandoff.registry.pendingSelection ??
                            relayHandoff.registry.selection).tag
            },
            set: { tag in
                guard let choice = RelayChoice(tag: tag) else { return }
                guard let selection = choice.selection else {
                    openRelaySetup()
                    return
                }
                relayHandoff.select(selection, desktopSessionActive: desktopSessionActive)
                client.clearTabletRelayObservation()
            }
        )
    }

    /// Transitional only: shown while the earlier address/service pairing is
    /// actually selected or pending, never as a way to add a Relay.
    private var showsEarlierPairing: Bool {
        relayHandoff.registry.offersEarlierPairing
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

    private func openRelaySetup() {
        guard let url = URL(string: "plank-relay-setup://open") else { return }
        setupOpenFailed = false
        openURL(url) { accepted in setupOpenFailed = !accepted }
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
            HStack {
                switch relayHandoff.state {
                case .identityChanged, .migrationConflict:
                    Button("Open Relay Setup") { openRelaySetup() }
                        .buttonStyle(.bordered)
                default:
                    EmptyView()
                }
                if case .migrationConflict = relayHandoff.state {
                    EmptyView()
                } else {
                    Button("Dismiss") { relayHandoff.dismiss() }
                        .buttonStyle(.borderless)
                }
            }
        }
    }
#endif
}
