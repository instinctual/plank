// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import CryptoKit
import Security

// Identical source in Setup and Client. Public receipts only: the protected
// access group authenticates the app-to-app approval, which an app URL cannot.
// Private identity keys keep their original, app-local Keychain services.
@MainActor
public enum DrawingRegistrationReceipt {
    private static let service = "la.instinctual.PLANK.DrawingRegistration"
    struct Record: Codable {
        let version: Int
        let requestID: String, clientIdentity: String, handoff: String
        let expires: Date
        var approved: Bool
        func matches(_ request: DrawingRegistrationRequest, approved expected: Bool, now: Date = Date()) -> Bool {
            version == 1 && requestID == request.requestID && clientIdentity == request.clientIdentity &&
                handoff == request.handoff && approved == expected && expires > now && expires <= now.addingTimeInterval(125)
        }
    }
    private static func query(account: String) throws -> [String:Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "PLANKRegistrationAccessGroup") as? String,
              group.hasSuffix(".la.instinctual.PLANK.DrawingRegistration"), !group.contains("$") else {
            throw DrawingRegistrationError.invalidRequest
        }
        return [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccessGroup as String: group, kSecAttrAccount as String: account]
    }
    private static func query(_ request: DrawingRegistrationRequest) throws -> [String:Any] {
        try query(account: request.requestID)
    }
    private static func read(_ request: DrawingRegistrationRequest, approved: Bool) throws -> Record {
        var q = try query(request); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, data.count <= 8192,
              let record = try? JSONDecoder().decode(Record.self, from: data), record.matches(request, approved: approved) else {
            throw DrawingRegistrationError.expired
        }
        return record
    }
    public static func create(_ request: DrawingRegistrationRequest) throws {
        let record = Record(version: 1, requestID: request.requestID, clientIdentity: request.clientIdentity,
            handoff: request.handoff, expires: Date().addingTimeInterval(120), approved: false)
        var q = try query(request)
        q[kSecValueData as String] = try JSONEncoder().encode(record)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
            throw DrawingRegistrationError.invalidRequest
        }
    }
    public static func requirePending(_ request: DrawingRegistrationRequest) throws {
        _ = try read(request, approved: false)
    }
    public static func approve(_ request: DrawingRegistrationRequest) throws {
        var record = try read(request, approved: false)
        record.approved = true
        let update = [kSecValueData as String: try JSONEncoder().encode(record)]
        guard SecItemUpdate(try query(request) as CFDictionary, update as CFDictionary) == errSecSuccess else {
            throw DrawingRegistrationError.expired
        }
    }
    public static func requireApproved(_ request: DrawingRegistrationRequest) throws {
        _ = try read(request, approved: true)
    }
    public static func remove(_ request: DrawingRegistrationRequest) {
        if let query = try? query(request) { SecItemDelete(query as CFDictionary) }
    }

    public static func wasRemoved(_ request: DrawingRegistrationRequest) -> Bool {
        guard let query = try? query(request) else { return false }
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound
    }

    // Only the two entitled apps can write this short-lived request to return
    // to Setup. It cannot grant access or replace a pending approval receipt.
    public enum Intent: String, Codable, Sendable { case register, repair }
    struct Offer: Codable {
        let digest: Data
        let intent: Intent
        let expires: Date

        init(url: URL, intent: Intent, now: Date) {
            digest = Data(SHA256.hash(data: Data(url.absoluteString.utf8)))
            self.intent = intent
            expires = now.addingTimeInterval(120)
        }

        func matches(_ url: URL, now: Date) -> Bool {
            expires > now && expires <= now.addingTimeInterval(125) &&
                digest == Data(SHA256.hash(data: Data(url.absoluteString.utf8)))
        }
    }

    private static let offerAccount = "setup-offer-v1"
    public static func offer(_ url: URL, intent: Intent) throws {
        try save(Offer(url: url, intent: intent, now: Date()), account: offerAccount)
    }

    public static func consumeOffer(_ url: URL) -> Intent? {
        guard let saved: Offer = load(account: offerAccount), saved.matches(url, now: Date()),
              let query = try? query(account: offerAccount),
              SecItemDelete(query as CFDictionary) == errSecSuccess else { return nil }
        return saved.intent
    }

    // Display-only evidence from Vision. Never used as a drawing credential,
    // permission to enroll, or proof that a tablet is currently connected.
    public struct Saved: Codable, Equatable, Sendable {
        public enum Transport: String, Codable, Sendable { case automatic, bluetooth, network }
        public let identity: String
        public let transport: Transport
        public let selected: Bool

        public init(identity: String, transport: Transport, selected: Bool) {
            self.identity = identity
            self.transport = transport
            self.selected = selected
        }
    }

    public static func saved(for identity: String) -> Saved? {
        guard let saved: Saved = load(account: "saved-v1-" + identity),
              saved.identity == identity else { return nil }
        return saved
    }

    public static func report(_ status: Saved) throws {
        guard saved(for: status.identity) != status else { return }
        try save(status, account: "saved-v1-" + status.identity)
    }

    private static func load<T: Decodable>(account: String) -> T? {
        guard var q = try? query(account: account) else { return nil }
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, data.count < 1024 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func save<T: Encodable>(_ value: T, account: String) throws {
        var q = try query(account: account)
        let data = try JSONEncoder().encode(value)
        let update = [kSecValueData as String: data]
        let result = SecItemUpdate(q as CFDictionary, update as CFDictionary)
        if result == errSecSuccess { return }
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        q[kSecValueData as String] = data
        guard result == errSecItemNotFound, SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
            throw DrawingRegistrationError.invalidRequest
        }
    }
}
