// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public struct RelayUSBDevice: Decodable, Identifiable, Sendable {
    public let id: String
    public let kind: String
    public let name: String
    public let port: String
    public let approved: Bool
    public let active: Bool
}

public struct RelayUSBStatus: Decodable, Sendable {
    let version: Int, id: Int, ok: Bool
    let error: String?
    public let devices: [RelayUSBDevice]?
    public let previewVersion: Int?
}

extension SetupCoordinator {
    public var canUseUSBInput: Bool {
        state.hasTrust && tabletStatus?.headsetAuthorized == true &&
            (canAdminister || tabletStatus?.canManageUSBInput == true)
    }

    public func usbDevices() {
        guard canUseUSBInput, let address = state.address, let id = state.beginCheck() else { return }
        let identity = DrawingRegistrationReceipt.clientIdentity ?? ""
        usbStatus = nil
        usbMessage = ""
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            defer {
                if self.state.operation == id {
                    self.state.cancel()
                    self.task = nil
                    self.offerVisionRegistration()
                }
            }
            do {
                try Task.checkCancellation()
                guard let relayKey = try self.keys.relayKey(address),
                      relayKey == self.handoffManagementIdentity else { throw RelaySetupError.invalidStoredKey }
                struct Request: Encodable {
                    let version = 1, id = 1, op = "usb-input"
                    let action: String, kind = "", device = "", clientIdentity: String
                }
                let request = Request(action: identity.isEmpty ? "list" : "sync", clientIdentity: identity)
                let replies = try await self.client.managementRequests(address: address,
                    privateKey: self.keys.clientKey(), relayKey: relayKey, payloads: [try JSONEncoder().encode(request)])
                try Task.checkCancellation()
                guard self.state.operation == id, self.state.address == address,
                      let bytes = replies.first else { return }
                let reply = try JSONDecoder().decode(RelayUSBStatus.self, from: bytes)
                guard reply.version == 1, reply.id == 1, reply.ok,
                      let devices = reply.devices, devices.count <= 8,
                      Set(devices.map(\.id)).count == devices.count else {
                    throw RelaySetupError.rejected(reply.error ?? "Update the Linux relay to use automatic USB input.")
                }
                self.usbStatus = reply
            } catch {
                guard self.state.operation == id else { return }
                self.usbMessage = error.localizedDescription
            }
        }
    }
}
