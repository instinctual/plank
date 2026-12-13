// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

public struct DrawingRegistrationTarget: Sendable {
    public let displayName: String
    public let managementIdentity: String
    public let descriptor: DrawingDescriptor
}

extension RelayPairingClient {
    func prepareDrawingRegistration(address: RelayAddress, privateKey: Data, relayKey: Data,
        request: DrawingRegistrationRequest, drawingIdentity: String, cancel: Bool = false) async throws {
        struct Command: Encodable {
            let version = 1, id = 1, op = "drawing-enrollment"
            let action: String, requestID: String, clientIdentity: String, drawingIdentity: String
        }
        struct Reply: Decodable {
            let version: Int, id: Int, ok: Bool
            let state: String?, requestID: String?, expiresIn: Int?, error: String?
        }
        let command = Command(action: cancel ? "cancel" : "prepare", requestID: request.requestID,
            clientIdentity: request.clientIdentity, drawingIdentity: drawingIdentity)
        let payload = try JSONEncoder().encode(command)
        let replies = try await managementRequests(address: address, privateKey: privateKey,
                                                  relayKey: relayKey, payloads: [payload])
        let reply = try JSONDecoder().decode(Reply.self, from: replies[0])
        guard reply.version == 1, reply.id == 1 else { throw RelaySetupError.protocolError }
        guard reply.ok else { throw RelaySetupError.rejected(reply.error ?? "Update the Relay package to register PLANK through Setup.") }
        guard reply.requestID == request.requestID, reply.state == (cancel ? "canceled" : "pending"),
              reply.expiresIn == (cancel ? 0 : 120) else { throw RelaySetupError.protocolError }
    }
}
