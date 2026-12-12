// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

extension SetupCoordinator {
    private var drawingDescriptor: DrawingDescriptor? {
        guard let management = handoffManagementIdentity,
              case let .handoffReady(raw)? = tabletStatus?.drawingHandoff else { return nil }
        var descriptor = raw
        if raw.bluetoothAvailable {
            // Match the private Setup pin, never the display name. A Bluetooth
            // UUID is a rendezvous hint, not authority in PLANK.
            for address in ([state.address].compactMap { $0 } + addresses) where address.linkType == 1 {
                if (try? keys.setupRelayKey(address)) == management {
                    descriptor.bluetoothIdentifier = address.bluetoothIdentifier
                    break
                }
            }
        }
        guard !descriptor.routes.isEmpty || descriptor.bluetoothIdentifier != nil else { return nil }
        return descriptor
    }

    /// Setup offers the handoff only on `handoffReady`. Every other outcome
    /// shows its own specific reason, and a missing drawing service is never
    /// reported as an authorization problem (contract §11).
    public var handoffAction: DrawingHandoffAction {
        var outcome = handoffManagementIdentity == nil ? nil : tabletStatus?.drawingHandoff
        if case .handoffReady? = outcome {
            outcome = drawingDescriptor.map(DrawingHandoffOutcome.handoffReady) ?? .drawingUnavailable("listener.noUsableAddress")
        }
        return DrawingHandoffAction(outcome: outcome, activity: state.activity, busy: state.busy)
    }

    /// Hands the relay to PLANK as an app link carrying public metadata only.
    ///
    /// A running tablet test owns capture, so it is stopped and allowed to
    /// finish releasing before the link is opened. A launch that does not
    /// succeed changes nothing: no capture is retained, no pairing is reset and
    /// the ready outcome stands, so the user can simply try again.
    public func useInPLANK(open: @MainActor (URL) async -> Bool) async {
        guard handoffAction.available, let identity = handoffManagementIdentity, let status = tabletStatus,
              let descriptor = drawingDescriptor else { return }
        handoffFallback = nil
        if state.activity == .observing || state.activity == .stoppingObservation {
            message = "Stopping the tablet test before handing off to PLANK…"
            stopTesting()
            await task?.value
            guard !state.busy else {
                handoffFallback = "The tablet test is still stopping. Run Use in PLANK again in a moment."
                return
            }
        }
        guard !Task.isCancelled, handoffManagementIdentity == identity,
              drawingDescriptor == descriptor, handoffAction.available else {
            handoffFallback = "This relay’s saved authorization could not be confirmed, so nothing was handed off. Check headset authorization and try again."
            return
        }
        let link: DrawingHandoffLink
        do {
            link = try DrawingHandoff.link(descriptor: descriptor,
                displayName: DrawingHandoff.displayName(status.hostname), managementIdentity: identity)
        } catch {
            handoffFallback = "This relay’s drawing endpoint could not be put into a PLANK link, so nothing was handed off."
            return
        }
        message = "Opening PLANK with this relay’s drawing endpoint…"
        let opened = await open(link.url)
        guard handoffManagementIdentity == identity, drawingDescriptor == descriptor else { return }
        guard opened else {
            handoffFallback = "PLANK did not open. Install or open PLANK on this headset, then run Use in PLANK again. Relays are added to PLANK only from here."
            message = "PLANK did not open. This relay is still set up and nothing changed."
            return
        }
        message = "PLANK was opened with this relay. First-time drawing registration returns here for your approval."
    }

    public func registerPLANK(_ inbox: DrawingEnrollmentInbox,
                              open: @escaping @MainActor (URL) async -> Bool) {
        guard !state.busy, !inbox.busy, inbox.live, let request = inbox.request,
              let target = inbox.target, let address = state.address,
              let operation = state.beginNetworkSettings() else {
            inbox.message = "Stop the current operation, then select and authorize the requested Relay."
            return
        }
        inbox.busy = true
        inbox.message = "Verifying the selected Relay…"
        task = Task { [weak self] in
            guard let self else { return }
            var preparedAddress: RelayAddress?
            var mutationAttempted = false
            var managementKey: Data?
            var privateKey: Data?
            do {
                await self.networkRefresh.cancelAndWait()
                guard let key = try self.keys.setupRelayKey(address),
                      key.map({ String(format: "%02x", $0) }).joined() == target.managementIdentity else {
                    throw DrawingRegistrationError.wrongRelay
                }
                try DrawingRegistrationReceipt.requirePending(request)
                managementKey = key
                let localKey = try self.keys.clientKey()
                privateKey = localKey
                try await self.client.withManagementSession {
                    var selected: RelayAddress?
                    var lastError: any Error = RelaySetupError.timedOut
                    for candidate in self.networkRoutes.ordered(self.addresses.isEmpty ? [address] : self.addresses) {
                        do {
                            let status = try await self.client.tabletStatus(address: candidate, privateKey: localKey, relayKey: key)
                            try Task.checkCancellation()
                            guard inbox.live, inbox.request == request, status.headsetAuthorized == true,
                                  status.enrollmentIdentity == key,
                                  case let .handoffReady(current) = status.drawingHandoff,
                                  current.drawingIdentity == target.descriptor.drawingIdentity else {
                                throw DrawingRegistrationError.wrongRelay
                            }
                            self.acceptTabletStatus(status, relayKey: key)
                            selected = candidate
                            break
                        } catch {
                            try Task.checkCancellation()
                            guard Self.transportFailure(error) else { throw error }
                            lastError = error
                        }
                    }
                    guard let selected else { throw lastError }
                    preparedAddress = selected
                    mutationAttempted = true
                    inbox.message = "Approving PLANK’s drawing key…"
                    // Exactly once. An ambiguous mutation is revoked, never
                    // retried on another route with the same request id.
                    try await self.client.prepareDrawingRegistration(address: selected, privateKey: localKey,
                        relayKey: key, request: request, drawingIdentity: target.descriptor.drawingIdentity)
                }
                try Task.checkCancellation()
                guard inbox.live, inbox.request == request else { throw DrawingRegistrationError.expired }
                try DrawingRegistrationReceipt.approve(request)
                _ = self.state.succeed(operation)
                inbox.message = "Opening PLANK to verify its drawing connection…"
                guard await open(request.url(reply: true)) else {
                    throw RelaySetupError.rejected("PLANK did not open. Registration was canceled; try again from Use in PLANK.")
                }
                inbox.busy = false
                inbox.dismiss(removeReceipt: false)
                self.message = "PLANK is verifying this Relay. No tablet button sequence is needed."
            } catch {
                // Revocation runs even if this operation was canceled. It is
                // authenticated and bounded; expiry remains the safety net if
                // the Relay can no longer be reached.
                if mutationAttempted, let selected = preparedAddress,
                   let key = managementKey, let localKey = privateKey {
                    await Task { @MainActor in
                        try? await self.client.prepareDrawingRegistration(address: selected, privateKey: localKey,
                            relayKey: key, request: request, drawingIdentity: target.descriptor.drawingIdentity, cancel: true)
                    }.value
                }
                if self.state.operation == operation { self.state.fail(operation, message: error.localizedDescription) }
                DrawingRegistrationReceipt.remove(request)
                inbox.busy = false
                inbox.message = error.localizedDescription + " Nothing was registered in PLANK."
            }
            if self.state.operation == nil { self.task = nil }
        }
    }
}
