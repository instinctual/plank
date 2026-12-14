// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import RelaySetupKit

struct AVPRelayView: View {
    @StateObject private var setup = SetupCoordinator()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var tabletToRemove: ManagedTablet?
    @State private var selectedTab = "relay"
    @State private var editingWifi = false
    @State private var forgettingRelay = false
    @State private var tabletExpanded = true
    @State private var pendingUSB: RelayUSBDevice?
    @State private var testingTablet = false
    @State private var launchFailed = false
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
              Tab("Devices", systemImage: "keyboard", value: "tablet") {
              ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if setup.state.activity == .managingTablets {
                        tabletManagementPage
                    } else {
                        Text("Devices").font(.largeTitle.bold())
                        DisclosureGroup(isExpanded: $tabletExpanded) {
                            VStack(alignment: .leading, spacing: 18) {
                                switch setup.state.step {
                                case .relay: Text("Select a relay to set up your devices.")
                                case .tablet: tabletPage
                                case .complete: completePage
                                }
                            }.padding(.top, 12)
                        } label: {
                            Label("Wacom tablet", systemImage: "pencil.tip")
                        }
                        Divider()
                        peripheral("keyboard", title: "USB Keyboard", symbol: "keyboard")
                        Divider()
                        peripheral("mouse", title: "USB Mouse", symbol: "computermouse")
                        if !setup.usbMessage.isEmpty {
                            Text(setup.usbMessage).font(.callout).foregroundStyle(.secondary)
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
                      if setup.tabletStatus?.drawingOnly == true {
                          ContentUnavailableView {
                              Label("Network settings", systemImage: "network")
                          } description: {
                              Text("Use the app that first set up this relay to change its network settings. Drawing works on this headset.")
                          }
                      } else if !setup.canAdminister {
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
                      RelayNetworkSettingsView(status: setup.networkStatus, authorized: setup.canAdminister,
                          busy: setup.state.busy, message: setup.networkMessage,
                          refresh: setup.refreshNetworkSettings, apply: setup.applyNetworkMode)
                      Divider()
                      RelayWifiView(status: setup.wifiStatus, enablePending: setup.wifiEnablePending, available: setup.wifiAvailable, saved: setup.wifiSaved,
                          moreAvailable: setup.wifiAvailableNext != nil, moreSaved: setup.wifiSavedNext != nil,
                          authorized: setup.canAdminister, busy: setup.state.busy, message: setup.wifiMessage,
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
                guard let request, setup.takeRegistrationOffer(request) else { return }
                selectedTab = "plank"
                setup.registerVision()
            }
            .onChange(of: selectedTab) { _, tab in
                if tab == "plank" { setup.refreshVisionRegistration() }
                if tab == "tablet" { setup.usbDevices() }
            }
            .task {
                for await _ in DrawingRegistrationReceipt.changes() {
                    guard !Task.isCancelled else { return }
                    setup.refreshVisionRegistration()
                }
            }
            .task(id: setup.visionSetup.deadline) {
                guard let deadline = setup.visionSetup.deadline else { return }
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) } catch { return }
                setup.refreshVisionRegistration()
            }
            .onChange(of: selectedTab != "tablet" && setup.state.activity == .observing) { _, shouldStop in
                if shouldStop { testingTablet = false; setup.stopTesting() }
            }
            .onChange(of: setup.canAdminister && !setup.state.busy && setup.usbStatus == nil &&
                       setup.usbMessage.isEmpty && selectedTab == "tablet") { _, refresh in
                if refresh { setup.usbDevices() }
            }
            .onChange(of: setup.state.address) { _, address in
                pendingUSB = nil
                if address == nil { selectedTab = "relay" }
                launchFailed = false
                resetRegistration = false
            }
            .task(id: "\(selectedTab)-\(scenePhase)-\(editingWifi)-\(setup.state.busy)-\(setup.canAdminister)-\(String(describing: setup.state.address))") {
                guard selectedTab == "network", scenePhase == .active, !editingWifi, !setup.state.busy, setup.canAdminister else { return }
                while !Task.isCancelled {
                    if setup.canAdminister, !setup.state.busy, !editingWifi { await setup.pollNetworkSettings() }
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
            else { setup.refreshVisionRegistration() }
        }
        .onDisappear { setup.pauseForInactivity() }
        .onOpenURL { url in
            // Launch-only. An external URL never starts an authorization.
            guard url == RelaySetupLink.open, !setup.state.busy,
                  !editingWifi, !testingTablet, !forgettingRelay else { return }
            selectedTab = setup.state.address == nil ? "relay" : (setup.state.hasTrust ? "plank" : "tablet")
        }
        .sheet(isPresented: $testingTablet, onDismiss: { setup.stopTesting() }) {
            TabletTestingView(setup: setup, test: setup.tabletTest)
        }
        .confirmationDialog("Allow this USB device in PLANK Vision?", isPresented: Binding(
            get: { pendingUSB != nil }, set: { if !$0 { pendingUSB = nil } }),
            titleVisibility: .visible, presenting: pendingUSB) { device in
                Button("Allow on This Headset") {
                    setup.usbDevices("allow", kind: device.kind, device: device.id)
                }
                Button("Cancel", role: .cancel) {}
        } message: { device in
            Text("This replaces the previous \(device.kind) approval. While enabled in a bookmark, \(device.name) will control the active remote desktop, including its login screen.")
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

    private func peripheral(_ kind: String, title: String, symbol: String) -> some View {
        let rows = (setup.usbStatus?.devices ?? []).filter { $0.kind == kind }
        let configured = setup.usbStatus?.configured?.contains(kind) == true
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                if setup.canAdminister {
                    ForEach(rows) { device in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(device.name)
                                Text("USB \(device.port)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if device.approved {
                                Button("Test") { setup.usbDevices("test", kind: kind, device: device.id) }
                                    .disabled(device.active)
                            } else {
                                Button("Allow…") { pendingUSB = device }
                            }
                        }
                    }
                    HStack {
                        Button("Refresh") { setup.usbDevices() }
                        if configured {
                            Button("Stop Sharing", role: .destructive) { setup.usbDevices("forget", kind: kind) }
                        }
                    }
                    Text("Enable this device in the Vision bookmark to use it. Test checks for activity only.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("Use the original authorized Setup app to manage USB devices.")
                }
            }.disabled(setup.state.busy).padding(.top, 12)
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Text(rows.contains(where: { $0.active }) ? "In use" :
                     rows.contains(where: { $0.approved }) ? "Allowed" :
                     setup.usbStatus == nil ? "Check devices" : rows.isEmpty ? "Disconnected" : "Connected")
                    .foregroundStyle(.secondary).font(.callout)
            }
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
                Text("Connect a tablet by USB or pair one over Bluetooth.")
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
                    if setup.canAdminister {
                        Button("Manage Tablets") { setup.manageTablets() }.disabled(setup.state.busy)
                    }
                }
                if setup.state.hasTablet && setup.tabletStatus?.selectedTabletOffline == true && !setup.state.busy {
                    Button("Check tablet status") { setup.refreshTabletStatus() }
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
                Button("Check Drawing Access") { setup.checkAuthorization() }
                    .disabled(setup.state.busy || !setup.state.hasTrust)
                DiagnosticResultView(result: setup.authorizationDiagnostic,
                    title: "Last drawing access check", context: setup.authorizationDiagnosticContext)
            }
            .padding(.top, 14)
        } label: {
            Label("Tests and Diagnostics", systemImage: "stethoscope")
        }
    }

    @ViewBuilder private var visionPage: some View {
        let action = setup.handoffAction
        if let address = setup.state.address, setup.state.hasTrust {
            VStack(alignment: .leading, spacing: 18) {
                Text("PLANK Vision").font(.largeTitle.bold())
                LabeledContent("Relay", value: address.description)
                if let status = setup.tabletStatus {
                    LabeledContent(RelayConnectionLabels.tabletToRelayTitle, value: RelayConnectionLabels.tabletToRelay(
                        usb: status.activeUSBTablet != nil, bluetoothSelected: status.selected != nil))
                }
                if action.available {
                    LabeledContent("Relay → PLANK Vision", value: RelayConnectionLabels.drawingOptions(
                        bluetooth: action.bluetoothAvailable, network: !action.routes.isEmpty))
                }
                Divider()
                visionStatus
                if !action.routes.isEmpty || action.reason != nil || setup.visionRegistration != nil {
                    DisclosureGroup("Connection Details") {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(action.routes, id: \.endpoint) { route in
                                LabeledContent(route.label, value: route.endpoint).textSelection(.enabled)
                            }
                            if let reason = action.reason {
                                Text(reason).font(.caption.monospaced()).textSelection(.enabled)
                            }
                            if setup.visionRegistration != nil && setup.visionSetup == .idle {
                                Button("Verify Again") { resetRegistration = true }
                                    .disabled(!setup.canRegisterVision)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                    }
                }
            }
            .confirmationDialog("Verify the drawing connection again?", isPresented: $resetRegistration) {
                Button("Verify Again") { setup.registerVision() }
            } message: {
                Text("Your tablet pairing and preferred drawing connection stay in place.")
            }
        } else {
            ContentUnavailableView {
                Label("Set up a tablet first", systemImage: "pencil.tip")
            } description: {
                Text("Pairing your tablet also sets up PLANK Vision on this headset.")
            } actions: {
                Button(setup.state.address == nil ? "Select Relay" : "Set Up Tablet") {
                    selectedTab = setup.state.address == nil ? "relay" : "tablet"
                }
            }
        }
    }

    @ViewBuilder private var visionStatus: some View {
        switch setup.visionSetup {
        case .preparing:
            ProgressView("Setting up drawing in PLANK Vision…")
        case .waitingForClient, .waitingForProof:
            Label("Relay ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            Text("Keep this window open. PLANK Vision will verify the relay automatically when it opens.")
                .foregroundStyle(.secondary)
            Button("Open PLANK Vision") {
                openURL(RelaySetupLink.vision) { launchFailed = !$0 }
            }.buttonStyle(.borderedProminent)
            if launchFailed {
                Text("Couldn’t open PLANK Vision. Check that it’s installed and up to date.").foregroundStyle(.orange)
            }
        case let .failed(reason):
            Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            Button("Try Again") { setup.registerVision() }
                .buttonStyle(.borderedProminent).disabled(!setup.canRegisterVision)
        case .idle:
            if let saved = setup.visionRegistration {
                Label(saved.selected ? "Selected in PLANK Vision" : "Saved in PLANK Vision",
                      systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                LabeledContent("Drawing preference", value: saved.transport.rawValue.capitalized)
                if saved.selected {
                    Text("Choose Relay Devices in the bookmark. You can also connect a Wacom from the Pen menu during a session.")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Text("To draw with this relay, select it in PLANK Vision under Settings → Tablet Relay.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else if setup.state.busy {
                ProgressView("Checking relay…")
            } else if setup.canRegisterVision {
                Button("Finish Setup") { setup.registerVision() }.buttonStyle(.borderedProminent)
                Text("This lets PLANK Vision on this headset use the selected devices.").foregroundStyle(.secondary)
            } else {
                Text(setup.handoffAction.available ? "Connect a tablet or allow a USB device in Devices." :
                     setup.handoffAction.message).foregroundStyle(.secondary)
                Button("Check Again") { setup.refreshTabletStatus() }
            }
        }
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
        } else if status?.selectedTabletOffline == true && status?.operating != true {
            Label("Paired but offline. Turn on or wake your Wacom.", systemImage: "moon.zzz")
                .foregroundStyle(.orange)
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
                }.disabled(closing || pending || status?.operating == true)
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
                if status.canManage && !status.operating && !pending &&
                    (status.phase == "scanning" || !status.candidates.isEmpty) {
                    addTablet(status)
                }
                if !trusted && status.initialSetup && status.canSetUpUSBInput == true {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Make this headset the administrator of the directly connected relay. Choose which devices to share in Devices.")
                            Button("Set Up USB Keyboard or Mouse") { operation("setup-usb-input", nil) }
                                .disabled(status.operating || pending)
                        }
                    } label: { Label("USB input", systemImage: "keyboard") }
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
                            Text("Selecting a USB tablet also sets up PLANK Vision on this headset. Bluetooth pairings stay saved.")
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
                }
                if status.canManage && status.bluetoothAvailable != false {
                    if !status.operating && !pending && status.phase != "scanning" && status.candidates.isEmpty {
                        addTablet(status)
                    }
                } else if status.canManage && status.bluetoothAvailable == false {
                    Text("Bluetooth pairing is unavailable without an adapter. USB tablets can still be used.")
                        .font(.callout).foregroundStyle(.secondary)
                } else if status.needsHeadsetRecovery {
                    Text("Update the Linux relay to use this tablet from another headset.")
                }
            } else {
                ProgressView(message)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func addTablet(_ status: TabletSetupStatus) -> some View {
        let scanning = status.phase == "scanning"
        let found = !status.candidates.isEmpty
        return GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                if found {
                    ForEach(status.candidates) { tablet in
                        HStack(spacing: 16) {
                            tabletIdentity(tablet)
                            Button("Pair") { operation("pair", tablet.id) }
                                .buttonStyle(.borderedProminent)
                                .disabled(!status.canChangeTablet)
                                .accessibilityLabel("Pair \(tablet.name), \(tablet.id)")
                        }
                    }
                    Text("Pairing also sets up PLANK Vision on this headset.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Scan Again") { operation("scan", nil) }.disabled(!status.canChangeTablet)
                } else if scanning {
                    ProgressView("Finding tablets… \(status.secondsRemaining) seconds remaining")
                    Text("Check that the blue light is blinking.").foregroundStyle(.secondary)
                } else {
                    if status.tablets.isEmpty && (status.usbTablets ?? []).isEmpty {
                        Text("For a wired connection, plug the tablet into the relay.")
                            .font(.callout).foregroundStyle(.secondary)
                        bluetoothPairingHelp
                    }
                    Button("Find Tablets") { operation("scan", nil) }
                        .buttonStyle(.borderedProminent).disabled(!status.canChangeTablet)
                }
                if found || scanning || !status.tablets.isEmpty || !(status.usbTablets ?? []).isEmpty {
                    DisclosureGroup("How to put a Wacom in pairing mode") {
                        bluetoothPairingHelp.padding(.top, 8)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
        } label: { Label("Add Tablet", systemImage: "plus.circle").font(.headline) }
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
                if !trusted && status.bluetoothAvailable != false {
                    VStack(alignment: .trailing) {
                        Button("Finish Setup") { operation("connect", tablet.id) }
                            .buttonStyle(.borderedProminent).disabled(!status.canChangeTablet || pending)
                        Text("Includes PLANK Vision on this headset").font(.caption).foregroundStyle(.secondary)
                    }
                } else if trusted {
                    Menu {
                        if !selected && status.activeUSBTablet == nil {
                            Button("Select Tablet") { operation("connect", tablet.id) }
                                .disabled(status.bluetoothAvailable == false)
                        } else if !tablet.connected && status.activeUSBTablet == nil {
                            Button("Reconnect") { operation("connect", tablet.id) }
                                .disabled(status.bluetoothAvailable == false)
                        }
                        Button("Remove Tablet…", role: .destructive) { remove(tablet) }
                            .disabled(status.bluetoothAvailable == false)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .accessibilityLabel("Manage \(tablet.name), \(tablet.id)")
                    }.disabled(!status.canChangeTablet || pending)
                }
            }
        }
    }
}
