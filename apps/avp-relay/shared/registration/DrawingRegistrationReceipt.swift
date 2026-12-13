// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Security
import notify

/// Only the two entitled apps can read these device-local records. Vision
/// publishes its public identity, Setup delivers short-lived authorizations,
/// and Vision reports success only after the relay has verified the proof.
@MainActor
public enum DrawingRegistrationReceipt {
    private static let service = DrawingAppLinks.registrationService
    private static let clientAccount = "vision-public-v2"
    nonisolated private static let ticketPrefix = "grant-v2-"

    private static func query(account: String? = nil) throws -> [String: Any] {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "PLANKRegistrationAccessGroup") as? String,
              group.hasSuffix("." + service), !group.contains("$") else {
            throw DrawingRegistrationError.invalidRequest
        }
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccessGroup as String: group]
        if let account { q[kSecAttrAccount as String] = account }
        return q
    }

    // A notification is only a wake-up hint. It carries no data or authority.
    // Re-read on subscription too, covering cold starts and suspended apps.
    public static func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            var token: Int32 = 0
            let status = notify_register_dispatch(service, &token, .main) { _ in continuation.yield(()) }
            if status == NOTIFY_STATUS_OK {
                continuation.onTermination = { [token] _ in notify_cancel(token) }
            }
            continuation.yield(())
        }
    }

    private static func changed() { notify_post(service) }

    public static var clientIdentity: String? {
        guard let key: String = load(account: clientAccount),
              PlankDrawingHandoffContract.isCanonicalIdentity(key), key.contains(where: { $0 != "0" }) else { return nil }
        return key
    }

    public static func publishClient(_ key: String) throws {
        guard PlankDrawingHandoffContract.isCanonicalIdentity(key), key.contains(where: { $0 != "0" }) else {
            throw DrawingRegistrationError.invalidRequest
        }
        if clientIdentity != key { try save(key, account: clientAccount) }
    }

    /// The grant lifetime starts before Setup sends prepare. Neither app
    /// can extend it on launch, retry or a change of foreground window.
    public struct Ticket: Codable, Equatable, Sendable {
        public let request: DrawingRegistrationRequest
        public let drawingIdentity: String
        public let expires: Date
        public init(request: DrawingRegistrationRequest, drawingIdentity: String, now: Date = Date()) {
            self.request = request
            self.drawingIdentity = drawingIdentity
            self.expires = now.addingTimeInterval(120)
        }
        fileprivate var account: String { DrawingRegistrationReceipt.ticketPrefix + request.requestID }

        public func matches(requestID: String, identity: String) -> Bool {
            requestID.replacingOccurrences(of: "-", with: "") == request.requestID && drawingIdentity == identity
        }

        public func valid(for client: String, now: Date = Date()) -> Bool {
            expires > now && expires <= now.addingTimeInterval(120) &&
                request.clientIdentity == client && drawingIdentity != client &&
                PlankDrawingHandoffContract.isCanonicalIdentity(drawingIdentity) && drawingIdentity.contains(where: { $0 != "0" })
        }
    }

    // Each request has a distinct account. Consuming an older receipt can
    // never delete a concurrent replacement for the same relay.
    public static func pending(for client: String) throws -> [Ticket] {
        var q = try query()
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var item: CFTypeRef?
        let result = SecItemCopyMatching(q as CFDictionary, &item)
        if result == errSecItemNotFound { return [] }
        guard result == errSecSuccess, let rows = item as? [[String: Any]] else { throw DrawingRegistrationError.invalidRequest }
        var tickets: [Ticket] = []
        for row in rows {
            guard let account = row[kSecAttrAccount as String] as? String, account.hasPrefix(ticketPrefix),
                  let ticket: Ticket = load(account: account, limit: 8192), ticket.account == account else { continue }
            if ticket.expires <= Date() { _ = consume(ticket); continue }
            if ticket.valid(for: client) { tickets.append(ticket) }
        }
        return tickets.sorted { $0.expires < $1.expires }
    }

    public static func deliver(_ ticket: Ticket) throws {
        guard let client = clientIdentity, ticket.valid(for: client) else { throw DrawingRegistrationError.expired }
        let previous = try pending(for: client)
        guard previous.count < 16, !previous.contains(where: { $0.drawingIdentity == ticket.drawingIdentity })
        else { throw DrawingRegistrationError.invalidRequest }
        var q = try query(account: ticket.account)
        q[kSecValueData as String] = try JSONEncoder().encode(ticket)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw DrawingRegistrationError.invalidRequest }
        changed()
    }

    /// Only the task which removes this exact ticket can begin the proof.
    public static func consume(_ ticket: Ticket) -> Bool {
        guard let q = try? query(account: ticket.account) else { return false }
        return SecItemDelete(q as CFDictionary) == errSecSuccess
    }

    // One result per drawing identity. A failure cannot erase an earlier
    // successful registration or imply failure of a later request.
    public static func reportFailure(_ ticket: Ticket) {
        try? save(ticket.request.requestID, account: "failed-v2-" + ticket.drawingIdentity)
    }

    public static func failed(identity: String, requestID: String) -> Bool {
        let failedID: String? = load(account: "failed-v2-" + identity)
        return failedID == requestID
    }

    // Display-only evidence. Never used as a drawing credential or proof that
    // the tablet is currently connected.
    public struct Saved: Codable, Equatable, Sendable {
        public enum Transport: String, Codable, Sendable { case automatic, bluetooth, network }
        public let identity: String
        public let transport: Transport
        public let selected: Bool
        public let client: String?
        public let requestID: String?

        public init(identity: String, transport: Transport, selected: Bool, client: String? = nil, requestID: String? = nil) {
            self.identity = identity
            self.transport = transport
            self.selected = selected
            self.client = client
            self.requestID = requestID
        }
    }

    public static func saved(for identity: String) -> Saved? {
        guard let saved: Saved = load(account: "saved-v1-" + identity),
              saved.identity == identity, let client = clientIdentity, saved.client == client else { return nil }
        return saved
    }

    public static func report(_ status: Saved) throws {
        guard status.client != nil, status.client == clientIdentity else { throw DrawingRegistrationError.invalidRequest }
        guard saved(for: status.identity) != status else { return }
        try save(status, account: "saved-v1-" + status.identity)
    }

    /// Setup can learn a new adapter after Vision has already been approved.
    /// This hint carries no grant. It belongs to one existing registration,
    /// independently of the user's current transport and picker choices.
    struct BluetoothHint: Codable, Equatable, Sendable {
        let identity: String
        let client: String
        let requestID: String?
        let peripheral: UUID

        init?(_ peripheral: UUID, for registration: Saved) {
            guard let client = registration.client,
                  PlankDrawingHandoffContract.isCanonicalIdentity(client),
                  PlankDrawingHandoffContract.isCanonicalIdentity(registration.identity),
                  registration.identity != client,
                  peripheral.uuidString != "00000000-0000-0000-0000-000000000000" else { return nil }
            self.identity = registration.identity
            self.client = client
            self.requestID = registration.requestID
            self.peripheral = peripheral
        }

        func matches(_ registration: Saved) -> Bool {
            self == BluetoothHint(peripheral, for: registration)
        }
    }

    public static func shareBluetooth(_ peripheral: UUID, for identity: String) throws {
        guard let registration = saved(for: identity),
              let hint = BluetoothHint(peripheral, for: registration) else { return }
        let account = "bluetooth-v1-" + identity
        let previous: BluetoothHint? = load(account: account)
        if previous != hint { try save(hint, account: account) }
    }

    public static func bluetoothIdentifier(for identity: String, client: String) -> UUID? {
        guard let hint: BluetoothHint = load(account: "bluetooth-v1-" + identity),
              hint.client == client, let registration = saved(for: identity),
              hint.matches(registration) else { return nil }
        return hint.peripheral
    }

    private static func load<T: Decodable>(account: String, limit: Int = 1024) -> T? {
        guard var q = try? query(account: account) else { return nil }
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, data.count <= limit else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func save<T: Encodable>(_ value: T, account: String) throws {
        var q = try query(account: account)
        let data = try JSONEncoder().encode(value)
        let update = [kSecValueData as String: data]
        let result = SecItemUpdate(q as CFDictionary, update as CFDictionary)
        if result == errSecSuccess { changed(); return }
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        q[kSecValueData as String] = data
        guard result == errSecItemNotFound, SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
            throw DrawingRegistrationError.invalidRequest
        }
        changed()
    }
}
