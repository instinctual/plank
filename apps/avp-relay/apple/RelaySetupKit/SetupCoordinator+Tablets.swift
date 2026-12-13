// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension SetupCoordinator {
    public func manageTablets() {
        guard let address = state.address, let id = state.beginTabletSetup() else { return }
        clearTabletStatus()
        finishingTabletSetup = nil
        tabletCommand = nil
        tabletCommandPending = false
        message = "Checking the relay’s saved tablets…"
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            do {
                try Task.checkCancellation()
                // Commissioning may use any reachable route; this is not the
                // transport-restricted test path.
                let (address, bootstrap) = try await self.availableRelay(address, testTransport: .automatic)
                guard self.state.operation == id else { return }
                self.state.useAddress(address, operation: id)
                let relayKey = try self.keys.relayKey(address)
                let privateKey = try self.keys.clientKey()
                let completedEnrollment = try await self.client.manageTablets(address: address, privateKey: privateKey, relayKey: relayKey,
                    bootstrap: bootstrap, onIdentity: { key in try self.keys.rememberSetupRelay(key, address: address) },
                    onAuthorized: { [weak self] key in
                        guard let self, self.state.operation == id, !Task.isCancelled else { throw CancellationError() }
                        try self.keys.saveRelay(key, address: address)
                        _ = self.state.authorizeTabletSetup(id)
                    }, nextCommand: { [weak self] in
                        guard let self, self.state.operation == id else { return nil }
                        let command = self.tabletCommand
                        self.tabletCommand = nil
                        return command
                    }, onStatus: { [weak self] status in
                        guard let self, self.state.operation == id else { return }
                        let saved = try? self.keys.relayKey(address)
                        self.acceptTabletStatus(status, relayKey: saved)
                        self.recordSetupConnection(address)
                        if let saved {
                            self.rememberNetworkRoutes(status, address: address, relayKey: saved)
                        }
                        self.state.updateTabletAvailability(status.canStartReadings, operation: id)
                        // An earlier status poll must not acknowledge a command
                        // queued while that poll was in flight.
                        if self.tabletCommand == nil { self.tabletCommandPending = false }
                        self.message = status.message
                    }, onProgress: { [weak self] message in
                        guard let self, self.state.operation == id else { return }
                        self.message = message
                    })
                guard self.state.finishTabletSetup(id) else { return }
                self.task = nil
                self.tabletCommandPending = false
                if completedEnrollment {
                    // The bootstrap session can pair a tablet but cannot
                    // supply drawing routes. Reopen as the verified owner.
                    self.refreshTabletStatus(afterSelection: true)
                }
                return
            } catch is CancellationError {
                guard self.state.operation == id else { return }
                _ = self.state.finishTabletSetup(id)
                if self.finishingTabletSetup == id && self.state.hasTrust {
                    self.finishingTabletSetup = nil
                    self.task = nil
                    self.tabletCommandPending = false
                    // Done on a previously authorized headset may follow adding
                    // its first tablet. Fetch fresh routes after releasing it.
                    self.refreshTabletStatus(afterSelection: true)
                    return
                }
                self.message = "Tablet setup closed. Saved pairings are retained."
            } catch {
                guard self.state.operation == id else { return }
                if let error = error as? RelaySetupError, case .identityChanged = error { self.relayIdentityChanged = true }
                self.state.fail(id, message: error.localizedDescription)
                self.message = error.localizedDescription
            }
            guard self.state.operation == nil else { return }
            self.task = nil
            self.tabletCommandPending = false

        }
    }

    public func tabletOperation(_ operation: String, tablet: String? = nil) {
        guard state.activity == .managingTablets, !tabletCommandPending,
              tabletStatus?.operating != true else { return }
        guard tabletStatus?.captureBusy != true else {
            message = TabletSetupStatus.captureBusyGuidance
            return
        }
        tabletCommand = (operation, tablet)
        tabletCommandPending = true
    }

    public func finishTabletSetup() {
        guard state.activity == .managingTablets else { return }
        finishingTabletSetup = state.operation
        message = "Closing tablet setup…"
        task?.cancel()
    }

    public func refreshTabletStatus(afterSelection: Bool = false) {
        refreshTabletStatus(reportAuthorization: false, afterSelection: afterSelection)
    }

    public func checkAuthorization() {
        refreshTabletStatus(reportAuthorization: true)
    }

    private func refreshTabletStatus(reportAuthorization: Bool, afterSelection: Bool = false) {
        guard let address = state.address, let id = state.beginCheck() else { return }
        let transport = reportAuthorization ? testTransport : .automatic
        if !reportAuthorization {
            state.updateTabletAvailability(false, operation: id)
            clearTabletStatus()
        }
        message = reportAuthorization ? "Checking this headset’s saved approval on the relay…" :
            "Checking whether the relay has a tablet…"
        if reportAuthorization { authorizationDiagnostic = .running(message) }
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            do {
                try Task.checkCancellation()
                let address = try await self.availableRelay(address, testTransport: transport).address
                guard let relayKey = try self.keys.relayKey(address) else { throw RelaySetupError.invalidStoredKey }
                let status = try await self.client.tabletStatus(address: address,
                    privateKey: self.keys.clientKey(), relayKey: relayKey)
                try Task.checkCancellation()
                guard self.state.operation == id else { return }
                self.state.useAddress(address, operation: id)
                self.acceptTabletStatus(status, relayKey: relayKey)
                self.recordSetupConnection(address)
                self.rememberNetworkRoutes(status, address: address, relayKey: relayKey)
                if status.headsetAuthorized != true {
                    self.state.cancel()
                    self.state.forget()
                    self.message = "This relay has not authorized the headset. Set up a tablet to finish authorization."
                    if reportAuthorization { self.authorizationDiagnostic = .failed(self.message) }
                } else {
                    self.state.updateTabletAvailability(status.canStartReadings, operation: id)
                    _ = self.state.succeed(id)
                    if reportAuthorization {
                        self.message = "The relay confirms this headset is authorized over \(address.transportName)."
                        self.authorizationDiagnostic = .passed(self.message)
                    } else {
                        self.message = ""
                        if afterSelection { self.offerVisionRegistration() }
                    }
                }
            } catch {
                guard self.state.operation == id else { return }
                if let error = error as? RelaySetupError, case .identityChanged = error { self.relayIdentityChanged = true }
                self.state.fail(id, message: error.localizedDescription)
                self.message = error.localizedDescription
                if reportAuthorization { self.authorizationDiagnostic = .failed(self.message) }
            }
            self.task = nil
        }
    }

    public func stopTesting() {
        guard state.stopObservation() else { return }
        tabletTest.reset()
        tabletTestConnection = nil
        message = "Stopping tablet test…"
        task?.cancel()
        // Keep state.busy until observe/preflight has completed disconnect.
        // Relay selection and Network refresh wait for this reservation to end.
    }

    public func startReadings() {
        guard tabletStatus?.captureBusy != true else {
            message = TabletSetupStatus.captureBusyGuidance
            return
        }
        guard let address = state.address, let id = state.beginObservation() else { return }
        let transport = testTransport
        tabletTest.reset()
        tabletTestConnection = nil
        message = "Verifying the relay and starting live tablet readings…"
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            do {
                try Task.checkCancellation()
                guard let relayKey = try self.keys.relayKey(address) else { throw RelaySetupError.invalidStoredKey }
                let candidates = self.networkRoutes.ordered(
                    self.addresses.isEmpty ? [address] : self.addresses, preferBluetooth: false)
                try await RelayTabletTest(client: self.client).run(addresses: candidates, transport: transport,
                    privateKey: self.keys.clientKey(), relayKey: relayKey,
                    onStatus: { [weak self] candidate, status in
                        guard let self, self.state.operation == id else { throw CancellationError() }
                        self.acceptTabletStatus(status, relayKey: relayKey)
                        self.recordSetupConnection(candidate)
                        self.rememberNetworkRoutes(status, address: candidate, relayKey: relayKey)
                        self.state.updateTabletAvailability(status.canStartReadings, operation: id)
                        if status.headsetAuthorized != true {
                            self.state.cancel()
                            self.state.forget()
                            self.message = "This relay has not authorized the headset. Set up a tablet to finish authorization."
                            self.task = nil
                        } else {
                            self.networkRoutes.succeeded(candidate)
                        }
                    }, onProgress: { [weak self] candidate, message in
                        guard let self, self.state.operation == id, self.state.activity == .observing else { return }
                        self.state.useAddress(candidate, operation: id)
                        self.message = message
                    }, onRetry: { [weak self] candidate in
                        guard let self, self.state.operation == id else { return }
                        self.networkRoutes.failed(candidate)
                        self.tabletTest.reset()
                        self.tabletTestConnection = nil
                        self.message = transport == .bluetoothOnly
                            ? "Bluetooth interrupted. Reconnecting over Bluetooth only…"
                            : "Connection interrupted. Reconnecting to the same authorized relay…"
                    }, onSample: { [weak self] candidate, sample in
                        guard let self, self.state.operation == id, self.state.activity == .observing else { return }
                        if !self.state.connectionVerified { self.state.verifyObservation(id) }
                        let activeTransport = candidate.linkType == 1 ? "Bluetooth · L2CAP" : candidate.transportName
                        if self.tabletTestConnection != activeTransport {
                            self.tabletTestConnection = activeTransport
                            self.networkRoutes.succeeded(candidate)
                        }
                        self.tabletTest.accept(sample)
                        let message = sample.attached ? "Receiving live tablet readings over \(candidate.transportName)." :
                            "The relay is connected. Reconnect the USB tablet or wake the Bluetooth tablet to resume input. Saved pairings are retained."
                        if self.message != message { self.message = message }
                    })
                try Task.checkCancellation()
                if self.state.finishObservation(id) { self.message = "Tablet test stopped." }
            } catch is CancellationError {
                guard self.state.finishObservation(id) else { return }
                self.tabletTest.reset()
                self.message = "Tablet test stopped."
            } catch {
                guard self.state.operation == id else { return }
                self.tabletTest.reset()
                self.state.fail(id, message: error.localizedDescription)
                self.message = error.localizedDescription
            }
            self.tabletTestConnection = nil
            self.task = nil
        }
    }
}
