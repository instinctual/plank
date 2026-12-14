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
    public let testing: String?
    public let tested: String?
}

extension SetupCoordinator {
    public var canUseUSBInput: Bool {
        state.hasTrust && tabletStatus?.headsetAuthorized == true &&
            (canAdminister || tabletStatus?.canManageUSBInput == true)
    }

    public func usbDevices(_ action: String = "sync", kind: String = "", device: String = "") {
        guard canUseUSBInput, let address = state.address, let id = state.beginCheck() else { return }
        let identity = DrawingRegistrationReceipt.clientIdentity ?? ""
        usbMessage = ""
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            defer {
                if self.state.operation == id {
                    self.state.cancel()
                    self.task = nil
                    if action == "sync" { self.offerVisionRegistration() }
                }
            }
            do {
                guard let relayKey = try self.keys.relayKey(address),
                      relayKey == self.handoffManagementIdentity else { throw RelaySetupError.invalidStoredKey }
                let privateKey = try self.keys.clientKey()
                // The pinned Setup connection, never an advertised name, authorizes the choice.
                for pass in 0...6 {
                    try Task.checkCancellation()
                    guard self.state.operation == id, self.state.address == address else { return }
                    struct Request: Encodable {
                        let version = 1, id = 1, op = "usb-input"
                        let action: String, kind: String, device: String, clientIdentity: String
                    }
                    let update = pass == 0 && (action != "sync" || !identity.isEmpty)
                    let request = Request(action: update ? action : "list", kind: pass == 0 ? kind : "",
                                          device: pass == 0 ? device : "", clientIdentity: identity)
                    let replies = try await self.client.managementRequests(address: address,
                        privateKey: privateKey, relayKey: relayKey, payloads: [try JSONEncoder().encode(request)])
                    try Task.checkCancellation()
                    guard self.state.operation == id, let bytes = replies.first else { return }
                    let reply = try JSONDecoder().decode(RelayUSBStatus.self, from: bytes)
                    guard reply.version == 1, reply.id == 1, reply.ok,
                          let devices = reply.devices, devices.count <= 8,
                          Set(devices.map(\.id)).count == devices.count else {
                        throw RelaySetupError.rejected(reply.error ?? "Update the Linux relay to use automatic USB input.")
                    }
                    self.usbStatus = reply
                    if action != "test" { break }
                    if reply.tested == kind {
                        self.usbMessage = "Input detected."
                        break
                    }
                    guard reply.testing == kind, pass < 6 else {
                        self.usbMessage = "No input detected. Try again."
                        break
                    }
                    self.usbMessage = kind == "keyboard" ? "Press a key within five seconds." : "Move the mouse within five seconds."
                    try await Task.sleep(for: .milliseconds(800))
                }
            } catch {
                guard self.state.operation == id else { return }
                self.usbMessage = error.localizedDescription
            }
        }
    }
}
