// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Opens the existing Setup window. This carries no enrollment or drawing authority.
public enum RelaySetupLink {
    public static let vision = URL(string: "\(DrawingAppLinks.vision)://open")!
    public static let open = URL(string: "\(DrawingAppLinks.setup)://open")!
}

// Public request data travels only through the protected registration group.
public struct DrawingRegistrationRequest: Codable, Equatable, Sendable {
    public let requestID: String
    public let clientIdentity: String
    public let handoff: String

    public init(requestID: String, clientIdentity: String, handoff: String) throws {
        guard Self.hex(requestID, count: 32), Self.hex(clientIdentity, count: 64),
              !requestID.allSatisfy({ $0 == "0" }), !clientIdentity.allSatisfy({ $0 == "0" }),
              !handoff.isEmpty, handoff.utf8.count <= 5462,
              handoff.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                  (48...57).contains($0) || $0 == 45 || $0 == 95 }), handoff.count % 4 != 1 else {
            throw DrawingRegistrationError.invalidRequest
        }
        self.requestID = requestID; self.clientIdentity = clientIdentity; self.handoff = handoff
    }
    private enum CodingKeys: String, CodingKey { case requestID, clientIdentity, handoff }
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(requestID: fields.decode(String.self, forKey: .requestID),
                      clientIdentity: fields.decode(String.self, forKey: .clientIdentity),
                      handoff: fields.decode(String.self, forKey: .handoff))
    }
    public var handoffURL: URL {
        var text = handoff.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        let object = Data(base64Encoded: text).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let version = (object?["version"] as? Int) == 2 ? 2 : 1
        // This only selects a URL path; the original bytes still undergo strict
        // version, duplicate-member, identity and route validation afterwards.
        return URL(string: "\(DrawingAppLinks.vision)://handoff/v\(version)?d=\(handoff)")!
    }
    private static func hex(_ value: String, count: Int) -> Bool {
        value.utf8.count == count && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
public enum DrawingRegistrationError: Error, LocalizedError {
    case invalidRequest, wrongRelay, expired
    public var errorDescription: String? {
        switch self {
        case .invalidRequest: "The PLANK registration request is invalid. Nothing was approved."
        case .wrongRelay: "Select and authorize the requested Relay in Setup before registering it with PLANK."
        case .expired: "Registration expired or was canceled. Try again in the PLANK tab of AVP Relay."
        }
    }
}
