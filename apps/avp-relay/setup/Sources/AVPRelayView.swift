// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RelaySetupKit

struct AVPRelayView: View {
    @StateObject private var setup = SetupCoordinator()
    @ObservedObject private var enrollment = DrawingEnrollmentInbox.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var tabletToRemove: ManagedTablet?
    @State private var selectedTab = "relay"
    @State private var editingWifi = false
    @State private var forgettingRelay = false
    @State private var testingTablet = false
    @State private var checkingVision = false
    @State private var registrationNotice = false
    @State private var resetRegistration = false

    init(setup: SetupCoordinator = SetupCoordinator()) {
        _setup = StateObject(wrappedValue: setup)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                let info = Bundle.main.infoDictionary ?? [:]
                Text(info["CFBundleDisplayName"] as? String ?? "PLANK AVP Relay").font(.title2.bold())
                let version = info["CFBundleShortVersionString"] as? String ?? "unknown"
                let build = info["CFBundleVersion"] as? String ?? "unknown"
                let branch = info["PLANKBuildBranch"] as? String ?? "local"
                Text("\(version) (\(build))" + (branch == "main" ? "" : " · \(branch)"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            TabView(selection: $selectedTab) {
              Tab("Select Relay", systemImage: "antenna.radiowaves.left.and.right", value: "relay") {
                  ScrollView {
                      VStack(alignment: .leading, spacing: 20) {
                          Text("Select your relay").font(.largeTitle.bold())
                          if let address = setup.state.address {
                              LabeledContent("Selected relay", value: address.description)
                          }
                          if setup.state.activity == .observing || setup.state.activity == .stoppingObservation {
                              ProgressView("Stopping tablet test…")
                          } else if setup.state.busy {
                              Text("Stop the current operation before selecting another relay.")
                              Button("Stop current operation") { setup.cancel() }
                          } else {
                              relayPage
                          }
                      }.padding(22)
                  }
              }
              Tab("Tablet", systemImage: "pencil.tip", value: "tablet") {
              ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if setup.state.activity == .managingTablets {
                        tabletManagementPage
                    } else {
                        Text(setup.state.step.title).font(.largeTitle.bold())
                        switch setup.state.step {
                        case .relay: Text("Select a relay to set up your tablet.")
                        case .tablet: tabletPage
                        case .complete: completePage
                        }
                    }
                    if setup.relayIdentityChanged {
                        Text("A fresh OS install creates a new relay pairing identity. Confirm that you reinstalled or replaced this relay before forgetting its saved identity.")
                            .font(.callout)
                        Button("Forget saved relay") { forgettingRelay = true }
                            .disabled(setup.state.busy)
                    }
                    if setup.state.address != nil && setup.state.activity != .managingTablets {
                        Divider()
                        diagnostics
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
              }
              }.disabled(setup.state.address == nil)
              Tab("Network", systemImage: "network", value: "network") {
              ScrollView {
                  VStack(alignment: .leading, spacing: 16) {
                      if let address = setup.state.address {
                          LabeledContent("Relay", value: address.description)
                      }
                      if !setup.state.hasTrust {
                          ContentUnavailableView {
                              Label("Finish tablet setup", systemImage: "lock.shield")
                          } description: {
                              Text("Set up a tablet to authorize network controls for this relay.")
                          } actions: {
                              Button("Set up tablet") { selectedTab = "tablet" }
                          }
                      } else {
                      Text(setup.networkConnectionMessage).font(.callout).foregroundStyle(.secondary)
                      if setup.state.activity == .stoppingObservation {
                          ProgressView("Stopping tablet test…")
                      } else if setup.state.busy && setup.state.activity != .managingNetwork {
                          Text("Stop the current tablet operation before changing network settings.")
                          Button("Stop current operation") { setup.cancel() }
                      }
                      RelayNetworkSettingsView(status: setup.networkStatus, authorized: setup.state.hasTrust,
                          busy: setup.state.busy, message: setup.networkMessage,
                          refresh: setup.refreshNetworkSettings, apply: setup.applyNetworkMode)
                      Divider()
                      RelayWifiView(status: setup.wifiStatus, enablePending: setup.wifiEnablePending, available: setup.wifiAvailable, saved: setup.wifiSaved,
                          moreAvailable: setup.wifiAvailableNext != nil, moreSaved: setup.wifiSavedNext != nil,
                          authorized: setup.state.hasTrust, busy: setup.state.busy, message: setup.wifiMessage,
                          action: setup.performWifi, more: { setup.moreWifiNetworks(saved: $0) },
                          editing: { editingWifi = $0 })
                      }
                  }.padding(22)
              }
              }.disabled(setup.state.address == nil)
              Tab("PLANK", image: "PlankFigurine", value: "plank") {
                  ScrollView {
                      visionPage
                          .frame(maxWidth: .infinity, alignment: .leading)
                          .padding(22)
                  }
              }
            }
            .onChange(of: setup.automaticRegistration) { _, request in
                guard let request, setup.takeRegistrationOffer(request), scenePhase == .active,
                      enrollment.request == nil, !editingWifi, !testingTablet else { return }
                selectedTab = "plank"
                Task { await openVision() }
            }
            .onChange(of: selectedTab) { _, tab in
                if tab == "plank" { setup.refreshVisionRegistration() }
            }
            .onChange(of: enrollment.request) { _, request in
                if request != nil {
                    checkingVision = false
                    if setup.state.hasTrust && !setup.state.busy { selectedTab = "plank" }
                }
            }
            .onChange(of: selectedTab != "tablet" && setup.state.activity == .observing) { _, shouldStop in
                if shouldStop { testingTablet = false; setup.stopTesting() }
            }
            .onChange(of: setup.state.address) { _, address in
                if address == nil { selectedTab = "relay" }
                checkingVision = false
                registrationNotice = false
                resetRegistration = false
            }
            .task(id: "\(selectedTab)-\(scenePhase)-\(editingWifi)-\(setup.state.busy)-\(setup.state.hasTrust)-\(String(describing: setup.state.address))") {
                guard selectedTab == "network", scenePhase == .active, !editingWifi, !setup.state.busy, setup.state.hasTrust else { return }
                while !Task.isCancelled {
                    if setup.state.hasTrust, !setup.state.busy, !editingWifi { await setup.pollNetworkSettings() }
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                }
            }
            if setup.state.activity != .managingTablets && selectedTab != "plank" &&
                !(selectedTab == "tablet" && setup.state.tabletSetupFailure != nil) &&
                (selectedTab == "network" || !setup.message.isEmpty) {
              HStack(alignment: .top, spacing: 10) {
                if setup.state.busy && !setup.state.connectionVerified { ProgressView().controlSize(.small) }
                Text(selectedTab == "network" ? "Configure USB networking and Wi-Fi above. Connection status is read-only." : setup.message)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("setup-status")
              }
            }
            HStack {
                Spacer()
                if setup.state.activity == .managingNetwork { Button("Stop waiting") { setup.cancel() } }
                else if setup.state.busy && setup.state.activity != .observing && setup.state.activity != .stoppingObservation && setup.state.activity != .managingTablets { Button("Cancel") { setup.cancel() } }
            }
        }
        .padding(28)
        .frame(minWidth: 680, idealWidth: 820, minHeight: 640, idealHeight: 760)
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { setup.pauseForInactivity() }
            else if selectedTab == "plank" { setup.refreshVisionRegistration() }
        }
        .onDisappear { setup.pauseForInactivity() }
        .onOpenURL { url in
            if url == RelaySetupLink.open {
                // Reuse the selected relay without interrupting a test or setup operation.
                guard !setup.state.busy, !editingWifi, !testingTablet,
                      !forgettingRelay, enrollment.request == nil else { return }
                selectedTab = setup.state.address == nil ? "relay" : (setup.state.hasTrust ? "plank" : "tablet")
            } else {
                enrollment.receive(url)
            }
        }
        .sheet(isPresented: Binding(get: { enrollment.request != nil }, set: { if !$0 { enrollment.dismiss() } })) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Allow PLANK Vision to use \(enrollment.target?.displayName ?? "this relay")?")
                    .font(.title2.bold())
                Text("This lets PLANK Vision receive your pen input during a desktop session.")
                    .foregroundStyle(.secondary)
                if !enrollment.message.isEmpty { Text(enrollment.message).font(.callout) }
                HStack {
                    Button("Cancel", role: .cancel) {
                        if enrollment.busy { setup.cancel() } else { enrollment.dismiss() }
                    }
                    Spacer()
                    if enrollment.busy { ProgressView() }
                    else {
                        Button("Allow PLANK Vision") {
                            setup.registerPLANK(enrollment) { url in
                                let opened = await launch(url)
                                checkingVision = opened
                                return opened
                            }
                        }.buttonStyle(.borderedProminent)
                        .disabled(setup.state.busy || !setup.state.hasTrust || !enrollment.live)
                    }
                }
            }.padding(28).frame(width: 560).interactiveDismissDisabled(enrollment.busy)
        }
        .sheet(isPresented: $testingTablet, onDismiss: { setup.stopTesting() }) {
            TabletTestingView(setup: setup, test: setup.tabletTest)
        }
        .confirmationDialog("Remove this tablet from the relay?", isPresented: Binding(
            get: { tabletToRemove != nil }, set: { if !$0 { tabletToRemove = nil } }), titleVisibility: .visible) {
            if let tablet = tabletToRemove {
                Button("Remove Tablet", role: .destructive) {
                    setup.tabletOperation("remove", tablet: tablet.id)
                    tabletToRemove = nil
                }.disabled(setup.tabletStatus?.canChangeTablet != true || setup.tabletCommandPending)
            }
        } message: {
            if let tablet = tabletToRemove {
                Text("\(tablet.name)\n\(tablet.id)\n\nThis forgets the tablet’s Bluetooth pairing on the relay. To use it again, put it into pairing mode and add it again. This headset remains authorized.")
            }
        }
        .confirmationDialog("Forget the saved pairing for \(setup.state.address?.description ?? "this relay")?",
                            isPresented: $forgettingRelay) {
            Button("Forget saved relay", role: .destructive) { setup.forgetSelectedRelay() }
        } message: {
            Text("Use this after reinstalling or replacing the relay. You will need to set up a tablet on it again. Other saved relays are retained.")
        }
    }

    private var relayPage: some View {
        RelayPicker(scanner: setup.scanner) { relay in
            setup.selectRelay(relay)
            if setup.state.address != nil { selectedTab = "tablet" }
        }
    }

    private var tabletPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            LabeledContent("Relay", value: setup.state.address?.description ?? "")
            if let reason = setup.state.tabletSetupFailure {
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("tablet-setup-error")
            } else {
                Text("Connect a tablet by USB or pair it over Bluetooth. The relay saves this headset’s authorization once the tablet is verified.")
                TabletCaptureStatusView(status: setup.tabletStatus)
            }
            HStack {
                Button(setup.state.tabletSetupFailure == nil ? "Set up a tablet" : "Try Again") {
                    setup.manageTablets()
                }.buttonStyle(.borderedProminent)
                if setup.state.tabletSetupFailure != nil {
                    Button("Select Relay") { selectedTab = "relay" }
                }
            }.disabled(setup.state.busy)
        }
    }

    private var tabletManagementPage: some View {
        TabletManagementView(status: setup.tabletStatus, relayName: setup.state.address?.description ?? "",
            message: setup.message, trusted: setup.state.hasTrust,
            pending: setup.tabletCommandPending,
            operation: { setup.tabletOperation($0, tablet: $1) },
            finish: { setup.finishTabletSetup() },
            remove: { tabletToRemove = $0 })
    }

    private var completePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label(setup.tabletStatus?.headsetAuthorized == true ? "Headset authorized" : "Saved headset pairing",
                  systemImage: setup.tabletStatus?.headsetAuthorized == true ? "checkmark.shield.fill" : "key.fill")
                .font(.title2).foregroundStyle(setup.tabletStatus?.headsetAuthorized == true ? Color.green : Color.secondary)
            LabeledContent("Relay", value: setup.state.address?.description ?? "")
            if let status = setup.tabletStatus {
                LabeledContent(RelayConnectionLabels.tabletToRelayTitle, value: RelayConnectionLabels.tabletToRelay(
                    usb: status.activeUSBTablet != nil, bluetoothSelected: status.selected != nil))
            }
            if let tablet = setup.tabletStatus?.activeUSBTablet {
                LabeledContent("Tablet", value: tablet.name)
            } else if let status = setup.tabletStatus,
                      let tablet = status.tablets.first(where: { $0.id == status.selected }) {
                LabeledContent("Tablet", value: tablet.name)
            }
            TabletCaptureStatusView(status: setup.tabletStatus)
            if setup.state.activity == .stoppingObservation {
                ProgressView("Stopping tablet test…")
            } else if setup.state.activity == .observing {
                Button(setup.state.connectionVerified ? "Stop Testing" : "Cancel connection") {
                    setup.stopTesting()
                }.buttonStyle(.borderedProminent)
            } else {
                HStack {
                    Button("Test Tablet") {
                        setup.startReadings()
                        testingTablet = setup.state.activity == .observing
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!setup.state.canObserve || setup.tabletStatus?.captureBusy == true)
                    Button("Manage Tablets") { setup.manageTablets() }.disabled(setup.state.busy)
                }
                if !setup.state.hasTablet {
                    if setup.tabletStatus?.captureBusy != true {
                        Text(setup.state.activity == .checking ? "Checking the relay’s tablets…" :
                             "Connect a USB tablet, or pair and select a Bluetooth tablet before testing.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    if !setup.state.busy {
                        Button("Check tablet status") { setup.refreshTabletStatus() }
                    }
                }
            }
        }
    }

    private var diagnostics: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 14) {
                LabeledContent(RelayConnectionLabels.setupConnectionTitle, value: setup.setupConnectionLabel)
                if let serial = setup.tabletStatus?.activeUSBTablet?.serial {
                    LabeledContent("Serial number", value: serial).textSelection(.enabled)
                }
                RelayTestTransportPicker(selection: Binding(
                    get: { setup.testTransport }, set: { setup.setTestTransport($0) }), busy: setup.state.busy)
                Button("Test Relay Connection") { setup.testRelayConnection() }.disabled(setup.state.busy)
                DiagnosticResultView(result: setup.connectionDiagnostic,
                    title: "Last connection test", context: setup.connectionDiagnosticContext)
                Button("Check Headset Authorization") { setup.checkAuthorization() }
                    .disabled(setup.state.busy || !setup.state.hasTrust)
                DiagnosticResultView(result: setup.authorizationDiagnostic,
                    title: "Last authorization check", context: setup.authorizationDiagnosticContext)
                OwnershipRecoveryView()
            }
            .padding(.top, 14)
        } label: {
            Label("Tests and Diagnostics", systemImage: "stethoscope")
        }
    }

    @ViewBuilder private var visionPage: some View {
        let action = setup.handoffAction
        let saved = setup.visionRegistration
        if let address = setup.state.address, setup.state.hasTrust {
            VStack(alignment: .leading, spacing: 18) {
                Text("PLANK Vision").font(.largeTitle.bold())
                LabeledContent("Relay", value: address.description)
                LabeledContent("Registration") {
                    if let saved {
                        Label("Registered", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            .accessibilityLabel(saved.selected ? "Registered and selected" : "Registered")
                    } else if setup.openingVision || checkingVision {
                        ProgressView("Waiting for Vision…").controlSize(.small)
                    } else {
                        Text("Not confirmed").foregroundStyle(.secondary)
                    }
                }
                if let saved {
                    LabeledContent("Drawing preference", value: saved.transport.rawValue.capitalized)
                    if !saved.selected {
                        Text("To draw with this relay, select it in PLANK Vision under Settings → Tablet Relay.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                if action.available {
                    LabeledContent("Bluetooth", value: action.bluetoothAvailable ? "Available" : "Unavailable")
                    LabeledContent("Network", value: action.routes.isEmpty ? "Unavailable" : "Available")
                } else if setup.state.busy {
                    ProgressView("Checking relay…")
                } else {
                    Text(action.message).foregroundStyle(.secondary)
                    Button("Check Again") { setup.refreshTabletStatus(afterSelection: true) }
                }
                if let failure = setup.handoffFallback {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                }
                if registrationNotice {
                    Text("PLANK Vision is ready.").foregroundStyle(.green).transition(.opacity)
                }
                if saved == nil && action.available && !checkingVision && !setup.openingVision && enrollment.request == nil {
                    Button("Register PLANK Vision") { Task { await openVision() } }
                        .buttonStyle(.borderedProminent)
                }
                Divider()
                DisclosureGroup("Connection Details") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(action.routes, id: \.endpoint) { route in
                            LabeledContent(route.label, value: route.endpoint).textSelection(.enabled)
                        }
                        if let reason = action.reason {
                            Text(reason).font(.caption.monospaced()).textSelection(.enabled)
                        }
                        if saved != nil {
                            Button("Refresh Connection") { Task { await openVision() } }
                            Button("Register Again") { resetRegistration = true }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
                    .disabled(setup.openingVision || !action.available || checkingVision)
                }
            }
            .confirmationDialog("Register PLANK Vision again?", isPresented: $resetRegistration) {
                Button("Register Again") { Task { await openVision(repair: true) } }
            } message: {
                Text("Use this if the relay no longer accepts your saved approval. Your tablet pairing stays in place.")
            }
            .task(id: checkingVision) {
                guard checkingVision else { return }
                // Setup cannot infer registration from the URL launch. Wait only
                // while completing this handoff, never poll during normal use.
                for _ in 0..<20 {
                    setup.refreshVisionRegistration()
                    if setup.visionRegistration != nil { break }
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                }
                checkingVision = false
            }
            .onChange(of: saved) { previous, current in
                if previous == nil && current != nil {
                    withAnimation { registrationNotice = true }
                }
            }
            .task(id: registrationNotice) {
                guard registrationNotice else { return }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                withAnimation { registrationNotice = false }
            }
        } else {
            ContentUnavailableView {
                Label("Set up a tablet first", systemImage: "pencil.tip")
            } description: {
                Text("PLANK Vision registration starts automatically after pairing.")
            } actions: {
                Button(setup.state.address == nil ? "Select Relay" : "Set Up Tablet") {
                    selectedTab = setup.state.address == nil ? "relay" : "tablet"
                }
            }
        }
    }

    private func launch(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            openURL(url) { continuation.resume(returning: $0) }
        }
    }

    private func openVision(repair: Bool = false) async {
        await setup.openVision(repair: repair, open: launch)
        if enrollment.request == nil && setup.handoffFallback == nil { checkingVision = true }
    }
}

struct DiagnosticResultView: View {
    let result: RelayDiagnostic
    var title = "Last result"
    var context: RelayVerifiedConnection?

    @ViewBuilder var body: some View {
        switch result {
        case .idle: EmptyView()
        case .running(let message): ProgressView(message)
        case .passed(let message):
            completed(message, systemImage: "checkmark.circle.fill", color: .green)
        case .failed(let message):
            completed(message, systemImage: "exclamationmark.circle.fill", color: .red)
        case .canceled: Text("Check canceled.").foregroundStyle(.secondary)
        }
    }

    /// A finished check is a previous result, labelled with when and over
    /// which transport it ran; it does not describe the connection now.
    private func completed(_ message: String, systemImage: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(context.map { RelayConnectionLabels.lastResultTitle(title, transport: $0.transport, finished: $0.at) } ?? title)
                .font(.caption).foregroundStyle(.secondary)
            Label(message, systemImage: systemImage).foregroundStyle(color)
        }
    }
}

struct OwnershipRecoveryView: View {
    var body: some View {
        DisclosureGroup("Lost or replaced headset?") {
            VStack(alignment: .leading, spacing: 10) {
                Text("An existing headset can restore access using its saved identity. To transfer the relay to a replacement headset, run this command over SSH on the relay:")
                Text("sudo plank-avp-relay-admin reset-headsets --yes")
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Text("This clears headset approvals and keeps the relay identity and tablet bonds. Then reopen tablet setup and select the tablet to finish setup with the replacement headset.")
            }.font(.callout).padding(.top, 10)
        }
    }
}

struct TabletCaptureStatusView: View {
    let status: TabletSetupStatus?

    @ViewBuilder var body: some View {
        if status?.captureBusy == true {
            VStack(alignment: .leading, spacing: 6) {
                Label("Tablet input is in use by PLANK", systemImage: "hand.raised.fill")
                    .foregroundStyle(.orange)
                Text("Stop the PLANK session, then check tablet status to test or change tablets.")
                    .font(.callout).foregroundStyle(.secondary)
            }.accessibilityIdentifier("tablet-capture-busy")
        } else if status?.captureActive == true {
            Label("Relay service is reading tablet input", systemImage: "pencil.tip")
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("tablet-capture-active")
        }
    }
}

struct TabletManagementView: View {
    let status: TabletSetupStatus?
    let relayName: String
    let message: String
    let trusted: Bool
    let pending: Bool
    let operation: (String, String?) -> Void
    let finish: () -> Void
    let remove: (ManagedTablet) -> Void
    @State private var closing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(trusted ? "Manage Tablets" : "Set Up Your Tablet").font(.largeTitle.bold())
                    Text(status?.hostname ?? relayName).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") {
                    closing = true
                    finish()
                }.disabled(closing || pending)
            }
            if closing {
                ProgressView("Closing tablet setup…")
            } else if let status {
                TabletCaptureStatusView(status: status)
                if status.operating {
                    ProgressView(status.message)
                    Text("\(status.secondsRemaining) seconds remaining").font(.callout).foregroundStyle(.secondary)
                } else if pending {
                    ProgressView("Updating tablets…")
                } else if status.phase == "failed" {
                    Label(status.message, systemImage: "exclamationmark.circle")
                        .foregroundStyle(.red)
                }
                if let tablets = status.usbTablets, !tablets.isEmpty {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(tablets) { tablet in
                                if tablet.id != tablets.first?.id { Divider() }
                                HStack(alignment: .top, spacing: 16) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(tablet.name).font(.headline)
                                        Text(tablet.serial.map { "Serial: \($0)" } ?? "USB port: \(tablet.port)")
                                            .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                                        Text(tablet.active ? "Selected · USB connected" : "USB connected")
                                            .font(.callout).foregroundStyle(.secondary)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    if status.canManage && (!trusted || !tablet.active) {
                                        Button(trusted ? "Select Tablet" : "Finish Setup") { operation("use-usb", tablet.id) }
                                            .disabled(!status.canChangeTablet || pending)
                                    }
                                }
                            }
                            Text("A single USB tablet is used automatically. Unplug the cable to disconnect; Bluetooth pairings stay saved.")
                                .font(.callout).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    } label: { Label("USB Tablets", systemImage: "cable.connector").font(.headline) }
                }
                if !status.tablets.isEmpty {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(status.tablets) { tablet in
                                if tablet.id != status.tablets.first?.id { Divider() }
                                savedTabletRow(tablet, status: status)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    } label: { Text("Saved Bluetooth Tablets").font(.headline) }
                } else if !status.attached && (status.usbTablets ?? []).isEmpty {
                    Text("No tablet connected").font(.headline)
                }
                if status.canManage && status.bluetoothAvailable != false {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 14) {
                            if status.tablets.isEmpty && (status.usbTablets ?? []).isEmpty &&
                                status.phase != "scanning" && !status.operating {
                                Text("For a wired connection, plug the tablet into the relay.")
                                    .font(.callout).foregroundStyle(.secondary)
                                bluetoothPairingHelp
                            } else {
                                DisclosureGroup("How to put a Wacom in pairing mode") {
                                    bluetoothPairingHelp.padding(.top, 8)
                                }
                            }
                            Button(status.phase == "scanning" ? "Scan Again" : "Find Tablets") {
                                operation("scan", nil)
                            }.buttonStyle(.borderedProminent).disabled(!status.canChangeTablet || pending)
                            if status.phase == "scanning" {
                                ProgressView("Scanning · \(status.secondsRemaining) seconds remaining")
                                ForEach(status.candidates) { tablet in
                                    HStack(alignment: .top, spacing: 16) {
                                        tabletIdentity(tablet)
                                        Button("Pair") { operation("pair", tablet.id) }
                                            .disabled(!status.canChangeTablet || pending)
                                            .accessibilityLabel("Pair \(tablet.name), \(tablet.id)")
                                    }
                                }
                                if status.candidates.isEmpty {
                                    Text("Waiting for a tablet. Check that the blue light is blinking.")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                    } label: { Label("Add Tablet", systemImage: "plus.circle").font(.headline) }
                    if !trusted {
                        Text("Pairing or reconnecting a tablet also authorizes this headset automatically.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                } else if status.canManage && status.bluetoothAvailable == false {
                    Text("Bluetooth pairing is unavailable without an adapter. USB tablets can still be used.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if status.needsHeadsetRecovery {
                    Text("This relay needs its approved headset or an ownership reset.")
                    OwnershipRecoveryView()
                }
            } else {
                ProgressView(message)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bluetoothPairingHelp: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("For Bluetooth, unplug the USB cable and turn on the tablet.")
            Text("**Intuos Pro with a Touch Ring** · Hold the center button for about 3 seconds.")
            Text("**Intuos Pro with a Bluetooth switch** · Choose channel 1 or 2, then hold the power button.")
            Text("**Intuos Bluetooth** · Hold the power button.")
            Text("When the blue light blinks, tap **Find Tablets** here, then **Pair** beside your Wacom.")
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("wacom-pairing-help")
    }

    private func tabletIdentity(_ tablet: ManagedTablet) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tablet.name).font(.headline)
            Text(tablet.id).font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func savedTabletRow(_ tablet: ManagedTablet, status: TabletSetupStatus) -> some View {
        let selected = status.selected == tablet.id && status.activeUSBTablet == nil
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                tabletIdentity(tablet)
                Text((selected ? "Selected · " : "") + (tablet.connected ? "Connected" : "Offline — wake tablet to reconnect"))
                    .font(.callout).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            if status.canManage {
                Menu {
                    if !trusted && status.bluetoothAvailable != false {
                        Button("Finish Setup") { operation("connect", tablet.id) }
                    } else if trusted && !selected && status.activeUSBTablet == nil {
                        Button("Select Tablet") { operation("connect", tablet.id) }
                            .disabled(status.bluetoothAvailable == false)
                    } else if trusted && !tablet.connected && status.activeUSBTablet == nil {
                        Button("Reconnect") { operation("connect", tablet.id) }
                            .disabled(status.bluetoothAvailable == false)
                    }
                    if trusted {
                        Button("Remove Tablet…", role: .destructive) { remove(tablet) }
                            .disabled(status.bluetoothAvailable == false)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Manage \(tablet.name), \(tablet.id)")
                }.disabled(!status.canChangeTablet || pending)
            }
        }
    }
}
