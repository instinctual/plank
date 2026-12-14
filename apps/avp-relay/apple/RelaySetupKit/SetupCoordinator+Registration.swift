// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public enum VisionSetupPhase: Equatable, Sendable {
    case idle, waitingForClient(until: Date), preparing
    case waitingForProof(id: String, until: Date)
    case failed(String)

    public var deadline: Date? {
        switch self {
        case let .waitingForClient(until), let .waitingForProof(_, until): until
        default: nil
        }
    }
}

extension SetupCoordinator {
    var drawingIdentity: String? {
        guard handoffManagementIdentity != nil,
              case let .handoffReady(descriptor)? = tabletStatus?.drawingHandoff else { return nil }
        return descriptor.drawingIdentity
    }

    public func refreshVisionRegistration() {
        guard let identity = drawingIdentity else { visionRegistration = nil; return }
        visionRegistration = DrawingRegistrationReceipt.saved(for: identity)
        if case let .waitingForProof(id, _) = visionSetup {
            if visionRegistration?.requestID == id {
                visionSetup = .idle
                return
            }
            if DrawingRegistrationReceipt.failed(identity: identity, requestID: id) {
                visionSetup = .failed("Vision couldn’t verify the relay. Check the connection and try again.")
                return
            }
        }
        if let deadline = visionSetup.deadline, deadline <= Date() {
            visionSetup = .failed("Setup timed out. Open PLANK Vision and try again. Your tablet is still paired.")
        } else if case .waitingForClient = visionSetup, DrawingRegistrationReceipt.clientIdentity != nil {
            registerVision()
        }
    }

    private var hasApprovedUSBInput: Bool {
        canAdminister && usbStatus?.devices?.contains(where: { $0.approved }) == true
    }

    public var canRegisterVision: Bool {
        // The native Mac relay can advertise a USB tablet without supporting
        // Setup's live preview. That tablet is still eligible for drawing.
        state.hasTrust && (state.hasTablet || tabletStatus?.activeUSBTablet != nil || hasApprovedUSBInput) &&
        tabletStatus?.captureBusy != true && !state.busy && handoffAction.available
    }

    private var canOfferRegistration: Bool {
        canRegisterVision && visionRegistration == nil && visionSetup == .idle
    }

    // Relay selection or a completed tablet operation can generate an offer.
    func offerVisionRegistration() {
        guard canOfferRegistration, automaticRegistration == nil else { return }
        automaticRegistration = UUID()
    }

    public func takeRegistrationOffer(_ id: UUID) -> Bool {
        guard automaticRegistration == id else { return false }
        automaticRegistration = nil
        return canOfferRegistration
    }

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

    // Selection, tablet setup or an explicit retry. Discovery alone cannot start it.
    public func registerVision() {
        guard canRegisterVision, let management = handoffManagementIdentity,
              let address = state.address, let status = tabletStatus, let descriptor = drawingDescriptor else { return }
        switch visionSetup {
        case .preparing, .waitingForProof: return
        default: break
        }
        guard let client = DrawingRegistrationReceipt.clientIdentity else {
            visionSetup = .waitingForClient(until: Date().addingTimeInterval(120))
            return
        }
        let request: DrawingRegistrationRequest
        let target: DrawingRegistrationTarget
        do {
            if let ticket = try DrawingRegistrationReceipt.pending(for: client)
                .first(where: { $0.drawingIdentity == descriptor.drawingIdentity }) {
                visionSetup = .waitingForProof(id: ticket.request.requestID, until: ticket.expires)
                return
            }
            let link = try DrawingHandoff.link(descriptor: descriptor,
                displayName: DrawingHandoff.displayName(status.hostname), managementIdentity: management)
            request = try DrawingRegistrationRequest(requestID: link.requestID.replacingOccurrences(of: "-", with: ""),
                clientIdentity: client, handoff: DrawingHandoff.base64url(link.payload))
            target = try DrawingHandoff.registrationTarget(request)
        } catch {
            visionSetup = .failed("Couldn’t prepare drawing access. Check that both PLANK apps are up to date.")
            return
        }
        guard let operation = state.beginCheck() else { return }
        visionSetup = .preparing
        let ticket = DrawingRegistrationReceipt.Ticket(request: request, drawingIdentity: descriptor.drawingIdentity)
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
                try Task.checkCancellation()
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
                            guard self.state.operation == operation, status.headsetAuthorized == true,
                                  status.enrollmentIdentity == key,
                                  case let .handoffReady(current) = status.drawingHandoff,
                                  current.drawingIdentity == target.descriptor.drawingIdentity else {
                                throw DrawingRegistrationError.wrongRelay
                            }
                            self.acceptTabletStatus(status, relayKey: key, via: candidate)
                            guard status.captureBusy != true else {
                                throw RelaySetupError.rejected(TabletSetupStatus.captureBusyGuidance)
                            }
                            guard status.canStartReadings || status.activeUSBTablet != nil || (status.canManage && self.hasApprovedUSBInput) else {
                                throw RelaySetupError.rejected("Wake or connect your Wacom before verifying again.")
                            }
                            guard self.drawingDescriptor == descriptor,
                                  DrawingRegistrationReceipt.clientIdentity == client else {
                                throw DrawingRegistrationError.wrongRelay
                            }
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
                    // Exactly once. An ambiguous mutation is revoked, never
                    // retried on another route with the same request id.
                    try await self.client.prepareDrawingRegistration(address: selected, privateKey: localKey,
                        relayKey: key, request: request, drawingIdentity: target.descriptor.drawingIdentity)
                }
                try Task.checkCancellation()
                guard self.state.operation == operation, self.drawingDescriptor == descriptor else {
                    throw DrawingRegistrationError.expired
                }
                try DrawingRegistrationReceipt.deliver(ticket)
                _ = self.state.succeed(operation)
                self.visionSetup = .waitingForProof(id: request.requestID, until: ticket.expires)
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
                if self.state.operation == operation {
                    self.state.fail(operation, message: error.localizedDescription)
                    self.visionSetup = .failed(error.localizedDescription)
                }
            }
            if self.state.operation == nil { self.task = nil }
        }
    }
}
