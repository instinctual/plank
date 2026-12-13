// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension SetupCoordinator {
    public func refreshNetworkSettings() { networkSettings(mode: nil, refreshWifiLists: true) }
    public func pollNetworkSettings() async {
        guard !state.busy, canAdminister, let address = state.address else { return }
        await networkRefresh.run { [weak self] in
            guard let self else { return }
            do {
                try await self.client.withManagementSession {
                    guard let key = try self.keys.relayKey(address) else { throw RelaySetupError.invalidStoredKey }
                    let privateKey = try self.keys.clientKey()
                    // Prefer the existing LAN for passive reads. Mutations retain
                    // their BLE preference so changing a subnet cannot lose the command.
                    let candidates = self.networkRoutes.ordered(self.addresses.isEmpty ? [address] : self.addresses,
                        preferBluetooth: false)
                    var failure: any Error = RelaySetupError.timedOut
                    for candidate in candidates {
                        do {
                            let statuses = try await self.client.networkAndWifiStatus(address: candidate,
                                privateKey: privateKey, relayKey: key)
                            try Task.checkCancellation()
                            guard !self.state.busy, self.state.address == address else { return }
                            self.networkStatus = statuses.0
                            self.networkMessage = statuses.0.message
                            self.networkRoutes.succeeded(candidate)
                            try await self.readWifi(candidate, privateKey: privateKey, relayKey: key, lists: false, status: statuses.1)
                            self.networkConnected(candidate)
                            return
                        } catch {
                            try Task.checkCancellation()
                            guard Self.transportFailure(error) else { throw error }
                            self.networkRoutes.failed(candidate)
                            self.networkConnectionMessage = "Reconnecting to the relay. Showing last confirmed settings."
                            failure = error
                        }
                    }
                    throw failure
                }
            } catch is CancellationError {
                // Leave the current status and the user's edits in place.
            } catch {
                guard !Task.isCancelled, !self.state.busy, self.state.address == address else { return }
                self.networkMessage = "Could not refresh: \(error.localizedDescription)"
                self.networkConnectionMessage = "Relay connection interrupted. Showing last confirmed settings; retrying automatically."
            }
        }
    }

    public func applyNetworkMode(_ mode: RelayNetworkMode) {
        guard networkStatus?.canChange == true, networkStatus?.mode != mode else { return }
        networkSettings(mode: mode)
    }

    private func networkSettings(mode: RelayNetworkMode?, refreshWifiLists: Bool = false) {
        guard canAdminister, let address = state.address, let id = state.beginNetworkSettings() else { return }
        let request = mode == nil ? nil : UUID().uuidString.lowercased()
        networkMessage = mode == nil ? "Reading connection status…" : "Changing network mode…"
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            do {
                try await self.client.withManagementSession {
                    try Task.checkCancellation()
                    guard let key = try self.keys.relayKey(address) else { throw RelaySetupError.invalidStoredKey }
                    let privateKey = try self.keys.clientKey()
                    // Reads use TCP first. A mode change prefers Bluetooth because
                    // it can remove the network path carrying the command.
                    var candidates = self.networkRoutes.ordered(self.addresses.isEmpty ? [address] : self.addresses,
                        preferBluetooth: mode != nil)
                    var selected: RelayAddress?
                    var wifi: RelayWifiStatus?
                    var lastError: any Error = RelaySetupError.timedOut
                    for candidate in candidates {
                        do {
                            if mode == nil {
                                let statuses = try await self.client.networkAndWifiStatus(address: candidate, privateKey: privateKey, relayKey: key)
                                self.networkStatus = statuses.0; wifi = statuses.1
                            } else {
                                self.networkStatus = try await self.client.networkSettings(address: candidate, privateKey: privateKey, relayKey: key)
                            }
                            try Task.checkCancellation()
                            selected = candidate
                            self.networkRoutes.succeeded(candidate)
                            break
                        } catch {
                            try Task.checkCancellation()
                            guard Self.transportFailure(error) else { throw error }
                            self.networkRoutes.failed(candidate)
                            lastError = error
                        }
                    }
                    guard let selected else { throw lastError }
                    self.state.useAddress(selected, operation: id)
                    self.networkConnected(selected)
                    if let mode, let request {
                        try Task.checkCancellation()
                        do {
                            self.networkStatus = try await self.client.networkSettings(address: selected, privateKey: privateKey,
                                relayKey: key, mode: mode, requestID: request)
                        } catch {
                            try Task.checkCancellation()
                            guard Self.transportFailure(error) else { throw error }
                            // The relay may have committed before its reply was
                            // lost. Only poll status; never resend this mutation.
                        }
                        self.networkMessage = "Changing network mode… Reconnecting to the same relay."
                        self.scanner.start()
                        defer { self.scanner.stop() }
                        let deadline = ContinuousClock.now + .seconds(90)
                        while ContinuousClock.now < deadline {
                            try await Task.sleep(for: .milliseconds(500))
                            for relay in self.scanner.relays {
                                for candidate in relay.addresses where candidate.advertisedKey == key && !candidates.contains(candidate) {
                                    candidates.append(candidate)
                                }
                            }
                            let candidate = self.networkRoutes.ordered(candidates)[0]
                            do {
                                let status = try await self.client.networkSettings(address: candidate, privateKey: privateKey, relayKey: key)
                                try Task.checkCancellation()
                                self.networkStatus = status
                                self.networkRoutes.succeeded(candidate)
                                if status.confirms(request, mode: mode) {
                                    self.state.useAddress(candidate, operation: id)
                                    self.networkConnected(candidate)
                                    self.addresses = candidates
                                    self.networkMessage = "\(mode.title) mode saved."
                                    return
                                }
                                if status.requestID == request && status.phase == "failed" {
                                    throw RelaySetupError.rejected(status.message)
                                }
                            } catch {
                                try Task.checkCancellation()
                                guard Self.transportFailure(error) else { throw error }
                                self.networkRoutes.failed(candidate)
                            }
                        }
                        throw RelaySetupError.rejected("The mode change has not been confirmed. Reconnect and refresh its status before trying again.")
                    } else {
                        self.networkMessage = self.networkStatus?.message ?? "Connection status refreshed."
                        do {
                            guard let wifi else { throw RelaySetupError.protocolError }
                            try await self.readWifi(selected, privateKey: privateKey, relayKey: key, lists: refreshWifiLists, status: wifi)
                        } catch {
                            try Task.checkCancellation()
                            self.wifiMessage = "Could not refresh Wi-Fi: \(error.localizedDescription)"
                        }
                    }
                }
                _ = self.state.succeed(id)
            } catch is CancellationError {
                guard self.state.operation == id else { return }
                self.state.cancel()
                self.networkMessage = "Status monitoring stopped. An accepted network change continues on the relay; refresh to check it."
            } catch {
                guard self.state.operation == id else { return }
                self.networkMessage = error.localizedDescription
                self.state.fail(id, message: error.localizedDescription)
            }
            guard self.state.operation == nil else { return }
            self.task = nil
        }
    }

    private func readWifi(_ address: RelayAddress, privateKey: Data, relayKey: Data, lists: Bool, status supplied: RelayWifiStatus? = nil) async throws {
        let previous = self.wifiStatus
        let status: RelayWifiStatus
        if let supplied { status = supplied }
        else { status = try await self.client.wifiStatus(address: address, privateKey: privateKey, relayKey: relayKey) }
        try Task.checkCancellation()
        self.wifiStatus = status
        self.wifiMessage = status.message
        // Keep Wi-Fi as a separate, identity-pinned route. Bonjour can retain
        // the removed Ethernet address for minutes after a USB cable change.
        if status.supported && status.phase != "unavailable" {
            self.addresses.removeAll { $0.networkHost != nil }
            for route in status.routes(name: address.description, relayKey: relayKey) where !self.addresses.contains(route) {
                self.addresses.append(route)
            }
        }
        if lists || wifiAvailableGeneration.isEmpty || previous?.requestID != status.requestID || previous?.phase != status.phase {
            wifiListsNeedRefresh = true
        }
        if status.supported && wifiListsNeedRefresh {
            let pages = try await self.client.wifiLists(address: address, privateKey: privateKey, relayKey: relayKey)
            try Task.checkCancellation()
            self.wifiAvailable = pages.0.networks; self.wifiSaved = pages.1.networks
            self.wifiAvailableGeneration = pages.0.generation; self.wifiSavedGeneration = pages.1.generation
            self.wifiAvailableNext = pages.0.next; self.wifiSavedNext = pages.1.next
            self.wifiListsNeedRefresh = false
        }
    }

    public func performWifi(_ action: RelayWifiAction) {
        guard wifiStatus?.canChange == true else {
            wifiMessage = wifiStatus?.message ?? "Select an authorized relay and refresh its Wi-Fi status."
            return
        }
        wifiOperation(action: action)
    }

    public func moreWifiNetworks(saved: Bool) {
        guard let offset = saved ? wifiSavedNext : wifiAvailableNext else { return }
        wifiOperation(page: (saved ? "saved" : "available", offset, saved ? wifiSavedGeneration : wifiAvailableGeneration))
    }

    private func wifiOperation(action: RelayWifiAction? = nil, page: (String, Int, String)? = nil) {
        guard canAdminister, let address = state.address, let id = state.beginNetworkSettings() else {
            wifiMessage = state.busy ? "Finish the current relay operation before changing Wi-Fi." :
                "Select a relay and finish tablet setup to authorize Wi-Fi controls."
            return
        }
        if case .enable(let enabled)? = action { wifiEnablePending = enabled }
        let request = UUID().uuidString.lowercased()
        switch action {
        case .scan:
            wifiMessage = "Scanning for nearby networks…"
            wifiAvailable = []
            wifiAvailableNext = nil
            wifiAvailableGeneration = ""
        case .join, .connect: wifiMessage = "Connecting to the selected network…"
        case .forget: wifiMessage = "Forgetting the network…"
        case .enable(let enabled): wifiMessage = enabled ? "Enabling Wi-Fi…" : "Disabling Wi-Fi…"
        case nil: wifiMessage = "Reading networks…"
        }
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            do {
                try await self.client.withManagementSession {
                    try Task.checkCancellation()
                    guard let key = try self.keys.relayKey(address) else { throw RelaySetupError.invalidStoredKey }
                    let privateKey = try self.keys.clientKey()
                    let changesLink: Bool
                    switch action {
                    case .enable, .join, .connect, .forget: changesLink = true
                    default: changesLink = false
                    }
                    var candidates = self.networkRoutes.ordered(self.addresses.isEmpty ? [address] : self.addresses,
                        preferBluetooth: changesLink)
                    var selected: RelayAddress?
                    var failure: any Error = RelaySetupError.timedOut
                    for candidate in candidates {
                        do {
                            self.wifiStatus = try await self.client.wifiStatus(address: candidate, privateKey: privateKey, relayKey: key)
                            try Task.checkCancellation()
                            selected = candidate
                            self.networkRoutes.succeeded(candidate)
                            break
                        } catch {
                            try Task.checkCancellation()
                            guard Self.transportFailure(error) else { throw error }
                            self.networkRoutes.failed(candidate)
                            failure = error
                        }
                    }
                    guard let selected else { throw failure }
                    self.state.useAddress(selected, operation: id)
                    self.networkConnected(selected)
                    if let page {
                        let result = try await self.client.wifiPage(address: selected, privateKey: privateKey, relayKey: key,
                                                                  kind: page.0, offset: page.1, generation: page.2)
                        try Task.checkCancellation()
                        guard result.generation == page.2, result.next == nil || result.next! > page.1 else { throw RelaySetupError.protocolError }
                        if page.0 == "saved" {
                            self.wifiSaved += result.networks.filter { row in !self.wifiSaved.contains(where: { $0.id == row.id }) }
                            self.wifiSavedNext = result.next
                        } else {
                            self.wifiAvailable += result.networks.filter { row in !self.wifiAvailable.contains(where: { $0.id == row.id }) }
                            self.wifiAvailableNext = result.next
                        }
                        self.wifiMessage = "Network list updated."
                    } else if let action {
                        try Task.checkCancellation()
                        do {
                            self.wifiStatus = try await self.client.wifiStatus(address: selected, privateKey: privateKey,
                                                                             relayKey: key, action: action, request: request)
                        } catch {
                            try Task.checkCancellation()
                            guard Self.transportFailure(error) else { throw error }
                            // Never repeat a mutation after an ambiguous lost reply.
                        }
                        self.scanner.start()
                        defer { self.scanner.stop() }
                        let deadline = ContinuousClock.now + .seconds(100)
                        var confirmed = false
                        while ContinuousClock.now < deadline {
                            try await Task.sleep(for: .milliseconds(500))
                            for relay in self.scanner.relays {
                                for endpoint in relay.addresses where endpoint.advertisedKey == key && !candidates.contains(endpoint) { candidates.append(endpoint) }
                            }
                            let endpoint = self.networkRoutes.ordered(candidates)[0]
                            do {
                                let status = try await self.client.wifiStatus(address: endpoint, privateKey: privateKey, relayKey: key)
                                try Task.checkCancellation()
                                self.wifiStatus = status; self.wifiMessage = status.message
                                self.networkRoutes.succeeded(endpoint)
                                if status.confirms(request) {
                                    self.state.useAddress(endpoint, operation: id)
                                    self.networkConnected(endpoint)
                                    self.addresses = candidates
                                    try await self.readWifi(endpoint, privateKey: privateKey, relayKey: key, lists: true, status: status)
                                    confirmed = true; break
                                }
                                if status.requestID == request && status.phase == "failed" { throw RelaySetupError.rejected(status.message) }
                            } catch {
                                try Task.checkCancellation()
                                guard Self.transportFailure(error) else { throw error }
                                self.networkRoutes.failed(endpoint)
                            }
                        }
                        guard confirmed else { throw RelaySetupError.rejected("Wi-Fi change has not been confirmed. Refresh its status before trying again.") }
                    }
                }
                _ = self.state.succeed(id)
            } catch is CancellationError {
                guard self.state.operation == id else { return }
                self.state.cancel()
                self.wifiMessage = "Stopped waiting. An accepted Wi-Fi change continues on the relay."
            } catch {
                guard self.state.operation == id else { return }
                self.wifiMessage = error.localizedDescription
                self.state.fail(id, message: error.localizedDescription)
            }
            guard self.state.operation == nil else { return }
            self.wifiEnablePending = nil
            self.task = nil
        }
    }
}
