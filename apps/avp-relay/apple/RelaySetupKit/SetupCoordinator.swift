// SPDX-License-Identifier: GPL-3.0-or-later
import Combine
import Foundation

public enum RelayDiagnostic: Equatable, Sendable {
    case idle, running(String), passed(String), failed(String), canceled
}

@MainActor
public final class SetupCoordinator: ObservableObject {
    @Published public internal(set) var state = SetupState()
    @Published public internal(set) var message = "Scan for the relay beside your tablet."
    public let tabletTest = TabletTestReadings()
    @Published public private(set) var testTransport = RelayTestTransport.load()
    @Published public internal(set) var tabletTestConnection: String?
    @Published public private(set) var connectionDiagnostic: RelayDiagnostic = .idle {
        didSet { connectionDiagnosticContext = Self.completed(connectionDiagnostic, transport: state.address?.transportName) }
    }
    @Published public internal(set) var authorizationDiagnostic: RelayDiagnostic = .idle {
        didSet { authorizationDiagnosticContext = Self.completed(authorizationDiagnostic, transport: state.address?.transportName) }
    }
    /// When and over which transport a completed diagnostic ran. Results are
    /// shown as previous results and cleared when the relay or test
    /// transport changes.
    @Published public private(set) var connectionDiagnosticContext: RelayVerifiedConnection?
    @Published public private(set) var authorizationDiagnosticContext: RelayVerifiedConnection?
    /// The last Setup → Relay management exchange that actually completed.
    @Published public private(set) var setupConnectionVerified: RelayVerifiedConnection?
    @Published public private(set) var tabletStatus: TabletSetupStatus?
    @Published public internal(set) var usbStatus: RelayUSBStatus?
    @Published public internal(set) var usbMessage = ""
    @Published public internal(set) var testingUSB: RelayUSBKind?
    public let usbTest = RelayUSBTestReadings()
    public var canAdminister: Bool {
        state.hasTrust && tabletStatus?.headsetAuthorized == true && tabletStatus?.canManage == true
    }
    /// The current setup attempt and the last verified result are distinct.
    @Published public internal(set) var visionSetup: VisionSetupPhase = .idle
    @Published public internal(set) var visionRegistration: DrawingRegistrationReceipt.Saved?
    @Published public internal(set) var automaticRegistration: UUID?
    @Published public internal(set) var tabletCommandPending = false
    @Published public internal(set) var relayIdentityChanged = false
    @Published public internal(set) var networkStatus: RelayNetworkStatus?
    @Published public internal(set) var networkConnectionMessage = "Connection not checked."
    @Published public internal(set) var networkMessage = "Select and authorize a relay to manage its network mode."
    @Published public internal(set) var wifiEnablePending: Bool?
    @Published public internal(set) var wifiStatus: RelayWifiStatus?
    @Published public internal(set) var wifiAvailable: [RelayWifiNetwork] = []
    @Published public internal(set) var wifiSaved: [RelayWifiNetwork] = []
    @Published public internal(set) var wifiMessage = "Open Network to manage the relay’s Wi-Fi."
    @Published public internal(set) var wifiAvailableNext: Int?
    @Published public internal(set) var wifiSavedNext: Int?
    var wifiAvailableGeneration = ""
    var wifiSavedGeneration = ""
    public let scanner = RelayScanner()
    var addresses: [RelayAddress] = []
    let keys = RelayKeyStore()
    let client = RelayPairingClient()
    var task: Task<Void, Never>?
    let networkRefresh = RelayBackgroundRefresh()
    var networkRoutes = RelayControlRoutes()
    var wifiListsNeedRefresh = true
    var tabletCommand: (String, String?)?
    var finishingTabletSetup: UUID?
    var handoffManagementIdentity: Data?

    public init() {}

    private static func completed(_ result: RelayDiagnostic, transport: String?) -> RelayVerifiedConnection? {
        switch result {
        case .passed, .failed: RelayVerifiedConnection(transport: transport ?? "Unknown", at: Date())
        case .idle, .running, .canceled: nil
        }
    }

    func recordSetupConnection(_ address: RelayAddress) {
        setupConnectionVerified = RelayVerifiedConnection(transport: address.transportName, at: Date())
    }

    /// Setup → Relay, worded from evidence: connected only while an operation
    /// is running on a verified link, otherwise the last verified exchange.
    public var setupConnectionLabel: String {
        RelayConnectionLabels.setupConnection(selectedTransport: state.address?.transportName,
            lastVerified: setupConnectionVerified,
            operationConnected: state.busy && state.connectionVerified)
    }

    /// Every decoded status becomes published state here, so the handoff offer
    /// can never come from a status the rest of the UI is not showing.
    ///
    /// Only a status that proves the relay's saved identity may supply the
    /// `managementIdentity` the drawing descriptor carries. Identities never substitute
    /// for one another, so this is kept separate from the drawing identity the
    /// descriptor names (contract §10.3).
    func acceptTabletStatus(_ status: TabletSetupStatus, relayKey: Data?, via address: RelayAddress) {
        let previous = drawingIdentity
        tabletStatus = status
        handoffManagementIdentity = status.headsetAuthorized == true && status.enrollmentIdentity != nil
            && status.enrollmentIdentity == relayKey ? relayKey : nil
        if previous != drawingIdentity {
            visionSetup = .idle
            automaticRegistration = nil
            refreshVisionRegistration()
        }
        // Only a verified management exchange on this peripheral can supply
        // a hint. A matching name or a nearby advertisement proves nothing.
        if address.linkType == 1, let identity = drawingIdentity,
           case let .handoffReady(descriptor) = status.drawingHandoff,
           descriptor.bluetoothAvailable {
            do {
                try DrawingRegistrationReceipt.shareBluetooth(address.bluetoothIdentifier, for: identity)
            } catch {
                visionSetup = .failed("Couldn’t share the Bluetooth connection. Open PLANK Vision and try again.")
            }
        }
    }

    func clearTabletStatus() {
        usbStatus = nil
        usbMessage = ""
        tabletStatus = nil
        handoffManagementIdentity = nil
        visionSetup = .idle
        automaticRegistration = nil
        visionRegistration = nil
    }

    public func setTestTransport(_ value: RelayTestTransport) {
        guard !state.busy, RelayTestTransport.isAvailable else { return }
        testTransport = value
        value.save()
        connectionDiagnostic = .idle
        authorizationDiagnostic = .idle
    }

    public func selectRelay(_ relay: AvailableRelay) {
        networkRefresh.cancel()
        guard !state.busy, let address = relay.addresses.first else { return }
        addresses = relay.addresses
        networkRoutes = RelayControlRoutes()
        wifiListsNeedRefresh = true
        scanner.stop()
        connectionDiagnostic = .idle
        authorizationDiagnostic = .idle
        relayIdentityChanged = false
        setupConnectionVerified = nil
        networkStatus = nil
        networkConnectionMessage = "Connection not checked."
        wifiStatus = nil
        wifiAvailable = []; wifiSaved = []
        wifiAvailableNext = nil; wifiSavedNext = nil
        wifiAvailableGeneration = ""; wifiSavedGeneration = ""
        wifiMessage = "Open Network to manage the relay’s Wi-Fi."
        networkMessage = "Open Network to check the selected relay’s settings."
        do {
            let trusted = try keys.relayKey(address) != nil
            guard state.selectRelay(address, trusted: trusted) else { return }
            message = "Checking the relay’s tablets…"
            clearTabletStatus()
            if trusted { refreshTabletStatus(reportAuthorization: false, offerDrawing: true) }
            else { manageTablets() }
        } catch { message = error.localizedDescription }
    }

    // Probe only read-only status during transport selection. Never replay a
    // tablet mutation when a setup session is interrupted.
    // No default: Bluetooth-only testing must not silently fall back to
    // automatic when a caller forgets to pass its captured preference.
    func availableRelay(_ selected: RelayAddress, testTransport: RelayTestTransport)
        async throws -> (address: RelayAddress, status: TabletSetupStatus) {
        let expected = try keys.setupRelayKey(selected) ?? selected.advertisedKey
        var failure: any Error = RelaySetupError.timedOut
        let candidates = try testTransport.candidates(networkRoutes.ordered(
            addresses.isEmpty ? [selected] : addresses, preferBluetooth: false))
        for address in RelayControlRoutes.fallbackOrder(candidates) {
            do {
                let status = try await client.setupStatus(address) { [weak self] in
                    self?.message = $0
                }
                try Task.checkCancellation()
                guard let key = status.enrollmentIdentity else { throw RelaySetupError.protocolError }
                if let advertised = address.advertisedKey, key != advertised { throw RelaySetupError.identityChanged }
                if let expected, key != expected { throw RelaySetupError.identityChanged }
                if let saved = try keys.setupRelayKey(address), key != saved { throw RelaySetupError.identityChanged }
                return (address, status)
            } catch {
                try Task.checkCancellation()
                guard Self.transportFailure(error) else { throw error }
                failure = error
            }
        }
        throw failure
    }

    static func transportFailure(_ error: any Error) -> Bool {
        guard let error = error as? RelaySetupError else { return false }
        switch error { case .network, .timedOut: return true; default: return false }
    }

    func networkConnected(_ address: RelayAddress) {
        recordSetupConnection(address)
        networkConnectionMessage = RelayConnectionLabels.setupConnectionTitle + ": " + setupConnectionLabel + "."
    }

    func rememberNetworkRoutes(_ status: TabletSetupStatus, address: RelayAddress, relayKey: Data) {
        guard status.headsetAuthorized == true, let identity = status.enrollmentIdentity,
              identity == relayKey, status.networkAddresses != nil, status.tcpPort != nil else { return }
        // Replace previous literal hints after DHCP or interface changes. Keep
        // Bonjour and Bluetooth discovery, and bound learned routes to eight.
        addresses.removeAll { $0.networkHost != nil }
        for route in status.routes(name: address.description, relayKey: relayKey) where !addresses.contains(route) {
            addresses.append(route)
        }
    }

    public func forgetSelectedRelay() {
        networkRefresh.cancel()
        guard !state.busy, let address = state.address else { return }
        do {
            try keys.forgetRelay(addresses.isEmpty ? [address] : addresses)
            state.forget()
            connectionDiagnostic = .idle
            authorizationDiagnostic = .idle
            relayIdentityChanged = false
            clearTabletStatus()
            tabletTest.reset()
            networkStatus = nil
            wifiStatus = nil
            wifiAvailable = []; wifiSaved = []
            wifiAvailableNext = nil; wifiSavedNext = nil
            wifiAvailableGeneration = ""; wifiSavedGeneration = ""
            message = "Saved relay identity forgotten. Set up a tablet on this relay again."
            manageTablets()
        } catch { message = error.localizedDescription }
    }

    public func testRelayConnection() {
        guard let address = state.address, let id = state.beginBluetoothTest() else { return }
        let transport = testTransport
        message = "Starting a connection test. No tablet is needed."
        connectionDiagnostic = .running(message)
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            do {
                try Task.checkCancellation()
                let candidates = try transport.candidates(self.networkRoutes.ordered(
                    self.addresses.isEmpty ? [address] : self.addresses, preferBluetooth: false))
                let (address, result) = try await self.client.testConnection(addresses: RelayControlRoutes.fallbackOrder(candidates)) { [weak self] candidate, message in
                    guard let self, self.state.operation == id else { return }
                    self.state.useAddress(candidate, operation: id)
                    self.message = message
                    self.connectionDiagnostic = .running(message)
                }
                try Task.checkCancellation()
                guard self.state.finishBluetoothTest(id) else { return }
                self.connectionDiagnostic = .passed("\(address.transportName): \(result)")
                self.message = "Communication passed in both directions over \(address.transportName)."
            } catch is CancellationError {
                guard self.state.finishBluetoothTest(id) else { return }
                self.connectionDiagnostic = .canceled
                self.message = "Connection test canceled. Existing pairing was not removed."
            } catch {
                guard self.state.operation == id else { return }
                self.state.fail(id, message: error.localizedDescription)
                self.message = error.localizedDescription
                self.connectionDiagnostic = .failed(self.message)
            }
            self.task = nil
        }
    }

    public func cancel() {
        networkRefresh.cancel()
        wifiEnablePending = nil
        if testingUSB != nil {
            stopUSBTest()
            return
        }
        if state.activity == .testingBluetooth {
            message = "Stopping the connection test…"
            connectionDiagnostic = .running(message)
            // Reserve the relay until the diagnostic finishes disconnecting.
            task?.cancel()
            return
        }
        if state.activity == .observing || state.activity == .stoppingObservation {
            stopTesting()
            return
        }
        if state.activity == .managingTablets {
            // Losing focus or cancelling is not a completed setup.
            finishingTabletSetup = nil
            task?.cancel()
            return
        }
        if state.activity == .managingNetwork {
            networkMessage = "Status monitoring stopped. An accepted network change continues on the relay; refresh to check it."
            wifiMessage = networkMessage
            // Keep controls busy until the canceled connection has torn down.
            task?.cancel()
            return
        }
        if visionSetup == .preparing { visionSetup = .idle }
        scanner.stop()
        task?.cancel()
        task = nil
        if case .running = connectionDiagnostic { connectionDiagnostic = .canceled }
        if case .running = authorizationDiagnostic { authorizationDiagnostic = .canceled }
        state.cancel()
        tabletTest.reset()
        message = "Operation canceled. Existing pairing was not removed."
    }

    public func pauseForInactivity() {
        networkRefresh.cancel()
        scanner.stop()
        if state.busy && visionSetup != .preparing {
            cancel()
            message = "Setup paused while the app is inactive. Retry when you return."
        }
    }
}
