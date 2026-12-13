import Combine
import Foundation
import Network
import Security

enum PlankRelayKeys {
    // Shared with PlankDrawingIdentityStore so the identity-indexed records
    // live in the same service as the legacy address- and service-keyed ones.
    static let service = PlankDrawingIdentityAccounts.keychainService

    static func read(_ account: String) throws -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else {
            throw PlankRelayError.keychain(status)
        }
        return data
    }

    static func write(_ value: Data, account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: value,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: value] as CFDictionary)
        }
        guard status == errSecSuccess else { throw PlankRelayError.keychain(status) }
    }

    static func clientPrivateKey() throws -> Data {
        let account = PlankDrawingIdentityAccounts.clientPrivateAccount
        if let existing = try read(account) {
            guard existing.count == 32 else { throw PlankRelayError.crypto }
            return existing
        }
        var key = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, key.count, &key) == errSecSuccess else {
            throw PlankRelayError.random
        }
        let data = Data(key)
        try write(data, account: account)
        return data
    }

    static func savedConnection(preferManualFallback: Bool = false) ->
        (endpoint: NWEndpoint, account: String)? {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "plank.vision.relayMode") == "bonjour",
           let name = defaults.string(forKey: "plank.vision.relayServiceName"),
           let domain = defaults.string(forKey: "plank.vision.relayServiceDomain"),
           !name.isEmpty, !domain.isEmpty {
            let account = PlankDrawingIdentityAccounts.legacyServiceAccount(name: name, domain: domain)
            // Discovery is local-subnet only. A previously verified address may
            // still be routable when the selected Bonjour service is not.
            // Keep the service's pinned key so a stale/reassigned IP cannot
            // silently change the Relay identity.
            if preferManualFallback,
               let address = defaults.string(forKey: "plank.vision.relayAddress"),
               let port = UInt16(exactly: defaults.integer(forKey: "plank.vision.relayPort")),
               !address.isEmpty, port > 0,
               let endpointPort = NWEndpoint.Port(rawValue: port) {
                return (.hostPort(host: NWEndpoint.Host(address), port: endpointPort),
                        account)
            }
            return (
                .service(name: name, type: "_plank-tablet._tcp", domain: domain,
                         interface: nil),
                account
            )
        }
        guard let address = defaults.string(forKey: "plank.vision.relayAddress"),
              let port = UInt16(exactly: defaults.integer(forKey: "plank.vision.relayPort")),
              !address.isEmpty, port > 0,
              let endpointPort = NWEndpoint.Port(rawValue: port) else { return nil }
        return (.hostPort(host: NWEndpoint.Host(address), port: endpointPort),
                PlankDrawingIdentityAccounts.legacyAddressAccount(address: address, port: Int(port)))
    }

    static func hasSavedPairing() -> Bool {
        guard let saved = savedConnection() else { return false }
        return (try? read(saved.account))?.count == 32
    }
}

// MARK: - Identity-indexed drawing connections (contract §10.9, §10.4)

enum PlankDrawingDefaultsKeys {
    static let identity = "plank.vision.drawingIdentity"
    static let displayName = "plank.vision.drawingDisplayName"
    static let routes = "plank.vision.drawingRoutes"
    static let migrationVersion = "plank.vision.drawingIdentityMigrationVersion"
    static let migrationConflict = "plank.vision.drawingIdentityMigrationConflict"
}

extension PlankRelayKeys {
    /// Every record in the existing service, so migration can re-index values
    /// that are already stored. There is no delete here by design.
    static func allRecords() throws -> [(account: String, value: Data)] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var items: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &items)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess, let rows = items as? [[String: Any]] else {
            throw PlankRelayError.keychain(status)
        }
        return rows.compactMap { row in
            guard let account = row[kSecAttrAccount as String] as? String,
                  let value = row[kSecValueData as String] as? Data else { return nil }
            return (account, value)
        }
    }

    /// Legacy, address- or service-keyed pins only. The Client private key and
    /// the identity-indexed records are excluded.
    static func legacyPinRecords() -> [PlankLegacyPinRecord] {
        guard let records = try? allRecords() else { return [] }
        return records.compactMap { record in
            guard record.account != PlankDrawingIdentityAccounts.clientPrivateAccount,
                  !PlankDrawingIdentityAccounts.isIdentityAccount(record.account),
                  record.value.count == 32 else { return nil }
            return PlankLegacyPinRecord(account: record.account,
                                        pinnedDrawingIdentity: record.value.hexadecimalText)
        }
    }

    static var drawingIdentityStore: PlankDrawingIdentityStore {
        PlankDrawingIdentityStore(read: { try read($0) },
                                  write: { try write($0, account: $1) })
    }

    static func routeDefaults() -> PlankLegacyRouteDefaults {
        let defaults = UserDefaults.standard
        let port = defaults.integer(forKey: "plank.vision.relayPort")
        return PlankLegacyRouteDefaults(
            mode: defaults.string(forKey: "plank.vision.relayMode"),
            serviceName: defaults.string(forKey: "plank.vision.relayServiceName"),
            serviceDomain: defaults.string(forKey: "plank.vision.relayServiceDomain"),
            address: defaults.string(forKey: "plank.vision.relayAddress"),
            port: port > 0 ? port : nil
        )
    }

    /// Additive migration, run at launch and before a handoff is evaluated. It
    /// never deletes, never overwrites and writes nothing at all on a conflict.
    @discardableResult
    static func migrateDrawingIdentityIndex() -> PlankDrawingMigrationEffect {
        let outcome = PlankDrawingMigrationPlanner.plan(
            legacyAccounts: legacyPinRecords(), defaults: routeDefaults()
        )
        let effect = (try? drawingIdentityStore.apply(outcome)) ?? .nothingToDo
        let defaults = UserDefaults.standard
        switch effect {
        case let .blockedByConflict(accounts):
            // Surfaced for the user to resolve; the version marker stays unset
            // so the conflict is re-reported until they choose.
            defaults.set(accounts, forKey: PlankDrawingDefaultsKeys.migrationConflict)
        case .created, .alreadyPresent, .nothingToDo:
            defaults.removeObject(forKey: PlankDrawingDefaultsKeys.migrationConflict)
            defaults.set(1, forKey: PlankDrawingDefaultsKeys.migrationVersion)
        }
        return effect
    }

    static func migrationConflictAccounts() -> [String] {
        UserDefaults.standard.stringArray(
            forKey: PlankDrawingDefaultsKeys.migrationConflict
        ) ?? []
    }

    /// What PLANK already knows. No pin is ever written from here.
    static func drawingTrustEnvironment(
        desktopSessionActive: Bool
    ) -> PlankDrawingTrustEnvironment {
        let records = (try? allRecords()) ?? []
        var approved = Set<String>()
        for record in records where record.value.count == 32 {
            if let identity = PlankDrawingIdentityAccounts
                .drawingIdentity(fromAccount: record.account),
                identity == record.value.hexadecimalText {
                approved.insert(identity)
            }
        }
        return PlankDrawingTrustEnvironment(
            approvedDrawingIdentities: approved,
            routeApprovals: PlankDrawingIdentityStore
                .routeApprovals(from: legacyPinRecords()),
            desktopSessionActive: desktopSessionActive
        )
    }

    // MARK: Registered Relays and the selected one

    static var registryStore: PlankRelayRegistryStore {
        PlankRelayRegistryStore(defaults: .standard)
    }

    /// The registered-Relay list. The first call after upgrading adopts the
    /// handoff-made selection, or keeps an earlier address/service pairing.
    static func relayRegistry() -> PlankRelayRegistry {
        registryStore.load(existingSelection: legacyDrawingSelection(),
                           hasEarlierPairing: hasSavedPairing())
    }

    static func saveRelayRegistry(_ registry: PlankRelayRegistry) {
        registryStore.save(registry)
        // Mirror the selected Relay into the pre-picker keys so an earlier
        // build still draws with it after a rollback. Nothing is deleted.
        if let selection = registry.activeRouteSelection {
            mirrorDrawingSelection(selection)
        }
    }

    /// Update a Relay whose drawing approval PLANK already holds.
    /// Callers only reach this when no desktop session is live.
    static func storeDrawingSelection(_ selection: PlankDrawingRouteSelection) {
        var registry = relayRegistry()
        registry.addFromSetup(selection)
        saveRelayRegistry(registry)
    }

    /// True when a desktop session should wait for and start a Relay link.
    /// Off never does, so no preflight or legacy fallback runs.
    static func sessionRelayConfigured() -> Bool {
        let registry = relayRegistry()
        switch registry.selection {
        case .off: return false
        case .relay: return registry.activeRelay.flatMap(pinnedKey) != nil
        case .earlierPairing: return hasSavedPairing()
        }
    }

    // MARK: Accepted route candidates

    /// Routes are public endpoint hints and are stored in UserDefaults; the
    /// pinned identity stays in the Keychain and is never written from a link.
    private static func mirrorDrawingSelection(_ selection: PlankDrawingRouteSelection) {
        let defaults = UserDefaults.standard
        defaults.set(selection.drawingIdentity, forKey: PlankDrawingDefaultsKeys.identity)
        defaults.set(selection.displayName, forKey: PlankDrawingDefaultsKeys.displayName)
        defaults.set(selection.routes.map { route -> [String: Any] in
            var encoded: [String: Any] = ["address": route.address,
                                          "port": Int(route.port)]
            if let interface = route.interface { encoded["interface"] = interface }
            if let kind = route.kind { encoded["kind"] = kind.rawValue }
            return encoded
        }, forKey: PlankDrawingDefaultsKeys.routes)
    }

    /// The pre-picker identity selection, read only for the one-time migration.
    private static func legacyDrawingSelection() -> PlankDrawingRouteSelection? {
        let defaults = UserDefaults.standard
        guard let identity = defaults.string(forKey: PlankDrawingDefaultsKeys.identity),
              PlankDrawingHandoffValidator.isCanonicalIdentity(identity),
              let encoded = defaults.array(forKey: PlankDrawingDefaultsKeys.routes)
                  as? [[String: Any]], !encoded.isEmpty else { return nil }
        let routes = encoded.compactMap { entry -> PlankDrawingRoute? in
            guard let address = entry["address"] as? String,
                  let port = entry["port"] as? Int,
                  let number = UInt16(exactly: port), number > 0 else { return nil }
            return PlankDrawingRoute(
                address: address, port: number,
                interface: entry["interface"] as? String,
                kind: (entry["kind"] as? String).flatMap(PlankDrawingRouteKind.init)
            )
        }
        guard !routes.isEmpty else { return nil }
        return PlankDrawingRouteSelection(
            drawingIdentity: identity,
            displayName: defaults.string(forKey: PlankDrawingDefaultsKeys.displayName) ?? "Relay",
            routes: routes
        )
    }

    static func pinnedKey(for relay: PlankRegisteredRelay) -> Data? {
        let account = PlankDrawingIdentityAccounts.identityAccount(relay.drawingIdentity)
        guard let key = try? read(account), key.count == 32,
              key.hexadecimalText == relay.drawingIdentity else { return nil }
        return key
    }

}

// MARK: - App-link inbox

enum PlankDrawingHandoffState: Equatable {
    case idle
    case ready(name: String, selected: Bool)
    /// An active desktop must release the tablet before the selection can change.
    case deferredUntilDisconnect(name: String)
    case registrationFailed
    case identityChanged(name: String)
    case migrationConflict(accounts: [String])
    /// A validation or trust refusal, carrying the contract identifier.
    case refused(reason: String)

    var message: String {
        switch self {
        case .idle:
            ""
        case let .ready(name, selected):
            selected ? "\(name) is ready for your next session." : "\(name) is registered. Select it under Tablet Relay to use it."
        case let .deferredUntilDisconnect(name):
            "Finish your desktop session to continue setting up \(name)."
        case .registrationFailed:
            "Couldn’t finish tablet setup. Open the PLANK tab in PLANK AVP Relay and try again."
        case let .identityChanged(name):
            "\(name) presented a different drawing identity. Nothing was saved and existing approvals were kept. Check the Relay in Relay Setup."
        case .migrationConflict:
            "Two saved approvals have different identities. Check the selected relay in PLANK AVP Relay."
        case let .refused(reason):
            "The Relay handoff link was refused (\(reason))."
        }
    }
}

/// Receives app links independently of which screen is showing, so a link that
/// arrives while any window is front is still handled exactly once.
@MainActor
final class PlankRelayHandoffInbox: ObservableObject {
    /// One inbox per process. The request deduplication set is deliberately
    /// process-lifetime and non-persistent (contract 10.5).
    static let shared = PlankRelayHandoffInbox()

    @Published private(set) var state: PlankDrawingHandoffState = .idle
    /// A single challenge may be in flight while the relay proves its identity.
    @Published private(set) var registration = PlankRelayRegistration()
    /// A picker change waiting for the live desktop session to end.
    @Published private(set) var registry = PlankRelayKeys.relayRegistry() {
        didSet { if oldValue != registry { reportSavedRegistrations() } }
    }

    private var gate = PlankDrawingHandoffGate()
    private var deferredDescriptor: PlankDrawingHandoffDescriptor?
    private var deferredTicket: DrawingRegistrationReceipt.Ticket?
    private var publishedClient: String?
    private var enrollmentTask: Task<Void, Never>?
    private var currentDesktopSessionActive = false
    private var successExpiry: Task<Void, Never>?

    init() {
        let conflicts = PlankRelayKeys.migrationConflictAccounts()
        if !conflicts.isEmpty { state = .migrationConflict(accounts: conflicts) }
    }

    private func reportSavedRegistrations(completed: DrawingRegistrationReceipt.Ticket? = nil) {
        guard let client = publishedClient else { return }
        for relay in registry.relays {
            let identity = relay.drawingIdentity
            let account = PlankDrawingIdentityAccounts.identityAccount(identity)
            guard let pin = try? PlankRelayKeys.read(account), pin.hexadecimalText == identity,
                  let transport = DrawingRegistrationReceipt.Saved.Transport(rawValue: relay.transport.rawValue)
            else { continue }
            let requestID = completed?.drawingIdentity == identity ? completed?.request.requestID :
                DrawingRegistrationReceipt.saved(for: identity)?.requestID
            try? DrawingRegistrationReceipt.report(.init(identity: identity, transport: transport,
                selected: registry.selection == .relay(identity), client: client, requestID: requestID))
        }
    }

    func receive(_ url: URL, desktopSessionActive: Bool) {
        if url == RelaySetupLink.vision {
            synchronizeRegistration(desktopSessionActive: desktopSessionActive)
            return
        }
        // A public handoff can update an already pinned route only. It cannot
        // produce or consume a drawing authorization.
        guard !registration.approving, deferredTicket == nil else { return }
        switch PlankDrawingHandoffValidator.validateAppLink(url.absoluteString) {
        case let .rejected(reason): state = .refused(reason: reason)
        case let .accepted(descriptor): evaluate(descriptor, desktopSessionActive: desktopSessionActive)
        }
    }

    /// Called when a desktop session ends, to honour the offer made in
    /// `deferredUntilDisconnect` without replaying anything.
    func desktopSessionChanged(_ active: Bool) {
        currentDesktopSessionActive = active
        if !active {
            desktopSessionEnded()
            synchronizeRegistration(desktopSessionActive: false)
        }
    }

    func desktopSessionEnded() {
        currentDesktopSessionActive = false
        var current = PlankRelayKeys.relayRegistry()
        if current.desktopSessionEnded() { PlankRelayKeys.saveRelayRegistry(current) }
        registry = current
        guard let descriptor = deferredDescriptor else {
            if case .deferredUntilDisconnect = state { state = .idle }
            return
        }
        deferredDescriptor = nil
        evaluate(descriptor, desktopSessionActive: false)
        if let deferredTicket {
            reportSavedRegistrations(completed: deferredTicket)
            self.deferredTicket = nil
        }
    }

    /// The picker. A change during a desktop session waits for disconnect.
    func select(_ choice: PlankRelaySelection, desktopSessionActive: Bool) {
        var current = PlankRelayKeys.relayRegistry()
        _ = current.request(choice, desktopSessionActive: desktopSessionActive)
        PlankRelayKeys.saveRelayRegistry(current)
        registry = current
    }

    func selectTransport(_ choice: PlankRelayTransportPreference, desktopSessionActive: Bool) {
        var current = PlankRelayKeys.relayRegistry()
        guard let relay = current.activeRelay else { return }
        _ = current.requestTransport(choice, identity: relay.drawingIdentity, desktopSessionActive: desktopSessionActive)
        PlankRelayKeys.saveRelayRegistry(current)
        registry = current
    }

    func reloadRegistry() { registry = PlankRelayKeys.relayRegistry() }

    private var canConnectFirstUSB: Bool {
        let current = PlankRelayKeys.relayRegistry()
        return !currentDesktopSessionActive && enrollmentTask == nil && !current.hasPickerChoices &&
            current.pendingSelection == nil && PlankRelayKeys.migrationConflictAccounts().isEmpty
    }

    /// Called only for an opted-in bookmark, before desktop input starts.
    /// A failed cable check must never prevent ordinary desktop sign-in.
    func connectFirstUSB() async {
#if PLANK_NATIVE_MAC_WACOM
        guard PlankMacTabletSource.saved.usesRegisteredRelay else { return }
#endif
        guard canConnectFirstUSB, let (interface, address, fingerprint) = await PlankRelayDiscovery.directUSB(),
              !Task.isCancelled, canConnectFirstUSB else { return }
        do {
            let (pin, port) = try await PlankRelayEnrollmentProof.proveDirectUSB(
                interface: interface, peer: address, fingerprint: fingerprint)
            try Task.checkCancellation()
            guard canConnectFirstUSB else { return }
            let identity = pin.hexadecimalText
            let account = PlankDrawingIdentityAccounts.identityAccount(identity)
            if let previous = try PlankRelayKeys.read(account), previous != pin { return }
            try PlankRelayKeys.write(pin, account: account)
            let route = PlankDrawingRoute(address: address, port: port, interface: nil, kind: .wired)
            PlankRelayKeys.storeDrawingSelection(.init(drawingIdentity: identity,
                displayName: "USB Wacom Relay", routes: [route]))
            reloadRegistry()
        } catch {
            // Older relays and non-USB configurations can still use Relay Setup.
            return
        }
    }

    // MARK: Device-local Setup authorizations

    // Keep verification independent of transient scene changes such as a
    // system permission prompt. Only one proof may run in this process.
    func synchronizeRegistration(desktopSessionActive: Bool) {
        currentDesktopSessionActive = desktopSessionActive
        guard enrollmentTask == nil,
              Bundle.main.object(forInfoDictionaryKey: "PLANKRegistrationAccessGroup") != nil else { return }
        do {
            let client = try PlankRelayEnrollmentProof.publicIdentity(for: PlankRelayKeys.clientPrivateKey())
            try DrawingRegistrationReceipt.publishClient(client)
            if publishedClient != client {
                publishedClient = client
                reportSavedRegistrations()
            }
            if !desktopSessionActive {
                var current = PlankRelayKeys.relayRegistry()
                var updated = false
                for relay in current.relays {
                    guard let id = DrawingRegistrationReceipt.bluetoothIdentifier(
                        for: relay.drawingIdentity, client: client),
                          PlankRelayKeys.pinnedKey(for: relay) != nil else { continue }
                    if current.learnBluetooth(id, for: relay.drawingIdentity, desktopSessionActive: desktopSessionActive) {
                        updated = true
                    }
                }
                if updated {
                    PlankRelayKeys.saveRelayRegistry(current)
                    registry = current
                }
            }
            guard let ticket = try DrawingRegistrationReceipt.pending(for: client).first else { return }
            guard case let .accepted(descriptor) = PlankDrawingHandoffValidator.validateAppLink(
                    ticket.request.handoffURL.absoluteString),
                  ticket.matches(requestID: descriptor.requestID, identity: descriptor.drawingIdentity) else {
                reject(ticket, as: .registrationFailed)
                return
            }
            guard !desktopSessionActive else {
                state = .deferredUntilDisconnect(name: descriptor.displayName)
                return
            }
            if case let .blockedByConflict(accounts) = PlankRelayKeys.migrateDrawingIdentityIndex() {
                reject(ticket, as: .migrationConflict(accounts: accounts))
                return
            }
            let environment = PlankRelayKeys.drawingTrustEnvironment(desktopSessionActive: false)
            // Require a fresh proof for repairs too. A saved status, URL or
            // notification is never evidence that the relay accepted this key.
            guard case .needsExplicitApproval = gate.evaluate(descriptor, environment: environment, repair: true) else {
                reject(ticket, as: .identityChanged(name: descriptor.displayName))
                return
            }
            guard DrawingRegistrationReceipt.consume(ticket) else { return }
            guard registration.offer(descriptor), registration.beginApproval() == descriptor else {
                DrawingRegistrationReceipt.reportFailure(ticket)
                return
            }
            state = .idle
            enrollmentTask = Task { [weak self] in
                guard let self else { return }
                await self.complete(ticket, descriptor: descriptor, client: client)
                self.enrollmentTask = nil
                self.synchronizeRegistration(desktopSessionActive: self.currentDesktopSessionActive)
            }
        } catch {
            state = .registrationFailed
        }
    }

    private func reject(_ ticket: DrawingRegistrationReceipt.Ticket, as error: PlankDrawingHandoffState) {
        if DrawingRegistrationReceipt.consume(ticket) { DrawingRegistrationReceipt.reportFailure(ticket) }
        state = error
    }

    private func complete(_ ticket: DrawingRegistrationReceipt.Ticket, descriptor: PlankDrawingHandoffDescriptor,
                          client: String) async {
        do {
            guard ticket.valid(for: client) else { throw DrawingRegistrationError.expired }
            let verified = try await PlankRelayEnrollmentProof.prove(ticket.request, descriptor: descriptor)
            try Task.checkCancellation()
            guard ticket.valid(for: client), DrawingRegistrationReceipt.clientIdentity == client,
                  case let .approved(approved) = registration.finish(relayKey: verified),
                  let pin = Data(hexadecimal: verified), pin.count == 32 else {
                throw DrawingRegistrationError.expired
            }
            let account = PlankDrawingIdentityAccounts.identityAccount(verified)
            if let previous = try PlankRelayKeys.read(account), previous != pin {
                throw DrawingRegistrationError.invalidRequest
            }
            try PlankRelayKeys.write(pin, account: account)
            // A desktop may have started during the proof. Keep its current
            // selection untouched until the session has ended.
            if currentDesktopSessionActive { deferredTicket = ticket }
            evaluate(approved, desktopSessionActive: currentDesktopSessionActive)
            if !currentDesktopSessionActive { reportSavedRegistrations(completed: ticket) }
        } catch {
            _ = registration.finish(relayKey: nil)
            DrawingRegistrationReceipt.reportFailure(ticket)
            state = .registrationFailed
        }
    }

    func dismiss() {
        if case .migrationConflict = state { return }
        state = .idle
    }

    private func evaluate(_ descriptor: PlankDrawingHandoffDescriptor,
                          desktopSessionActive: Bool) {
        if case let .blockedByConflict(accounts) =
            PlankRelayKeys.migrateDrawingIdentityIndex() {
            state = .migrationConflict(accounts: accounts)
            return
        }
        let environment = PlankRelayKeys.drawingTrustEnvironment(
            desktopSessionActive: desktopSessionActive
        )
        switch gate.evaluate(descriptor, environment: environment) {
        case let .verifyThenConnect(selection):
            PlankRelayKeys.storeDrawingSelection(selection)
            registry = PlankRelayKeys.relayRegistry()
            state = .ready(name: registry.displayName(for: selection.drawingIdentity)
                               ?? selection.displayName,
                           selected: registry.selection == .relay(selection.drawingIdentity))
            successExpiry?.cancel()
            successExpiry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                if let self, case .ready = self.state { self.dismiss() }
            }
        case .duplicateRequest:
            // Raise the existing presentation; no second confirmation and no
            // second connection attempt. A repeat is never proof of trust.
            break
        case .desktopSessionActive:
            deferredDescriptor = descriptor
            state = .deferredUntilDisconnect(name: descriptor.displayName)
        case .drawingIdentityMismatch:
            state = .identityChanged(name: descriptor.displayName)
        case .needsExplicitApproval:
            state = .registrationFailed
        }
    }
}
