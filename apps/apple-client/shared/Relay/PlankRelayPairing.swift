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
        switch relayRegistry().selection {
        case .off: false
        case .relay: savedDrawingConnection(attempt: 0) != nil
        case .earlierPairing: hasSavedPairing()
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

    /// The identity-indexed selection point. The route is only a hint: the
    /// caller still completes the authenticated drawing handshake against this
    /// pin before reporting a connection or forwarding any input.
    static func savedDrawingConnection(attempt: Int) ->
        (endpoint: NWEndpoint?, account: String, routeLabel: String, bluetoothIdentifier: UUID?)? {
        guard let relay = relayRegistry().activeRelay,
              let route = relay.connectionRoute(attempt: attempt) else { return nil }
        let account = PlankDrawingIdentityAccounts.identityAccount(relay.drawingIdentity)
        guard (try? read(account))?.count == 32 else { return nil }
        switch route {
        case let .bluetooth(identifier): return (nil, account, route.label, identifier)
        case let .network(network):
            guard let port = NWEndpoint.Port(rawValue: network.port) else { return nil }
            return (.hostPort(host: NWEndpoint.Host(network.address), port: port), account, route.label, nil)
        }
    }

}

// MARK: - App-link inbox

enum PlankDrawingHandoffState: Equatable {
    case idle
    case ready(name: String, selected: Bool)
    /// Declined during an active desktop session, offered after disconnect.
    case deferredUntilDisconnect(name: String)
    /// Routed to PLANK's existing explicit physical approval flow.
    case needsApproval(name: String)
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
        case let .needsApproval(name):
            "\(name) needs a one-time drawing approval on this headset before PLANK can use it."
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
    /// The validated descriptor awaiting the one-time drawing approval. The
    /// registration sheet is shown exactly while this is pending.
    @Published private(set) var registration = PlankRelayRegistration()
    /// A picker change waiting for the live desktop session to end.
    @Published private(set) var registry = PlankRelayKeys.relayRegistry() {
        didSet { if oldValue != registry { reportSavedRegistrations() } }
    }

    private var gate = PlankDrawingHandoffGate()
    private var deferredDescriptor: PlankDrawingHandoffDescriptor?
    @Published private(set) var enrollmentStatus = ""
    private var pendingHandoffURL: URL?
    private var automaticRequestID: String?
    private var setupRequest: DrawingRegistrationRequest?
    private var setupDeadline: ContinuousClock.Instant?
    var awaitingSetup: Bool { setupRequest != nil && !registration.approving }
    private var enrollmentTask: Task<Void, Never>?
    private var currentDesktopSessionActive = false
    private var successExpiry: Task<Void, Never>?

    init() {
        let conflicts = PlankRelayKeys.migrationConflictAccounts()
        if !conflicts.isEmpty { state = .migrationConflict(accounts: conflicts) }
        else { reportSavedRegistrations() }
    }

    private func reportSavedRegistrations() {
#if os(visionOS)
        guard Bundle.main.object(forInfoDictionaryKey: "PLANKRegistrationAccessGroup") != nil else { return }
        for relay in registry.relays {
            let identity = relay.drawingIdentity
            let account = PlankDrawingIdentityAccounts.identityAccount(identity)
            guard let pin = try? PlankRelayKeys.read(account), pin.hexadecimalText == identity,
                  let transport = DrawingRegistrationReceipt.Saved.Transport(rawValue: relay.transport.rawValue)
            else { continue }
            try? DrawingRegistrationReceipt.report(.init(identity: identity, transport: transport,
                                                        selected: registry.selection == .relay(identity)))
        }
#endif
    }

    func receive(_ url: URL, desktopSessionActive: Bool) {
        currentDesktopSessionActive = desktopSessionActive
        if url.host == "enrollment" {
            finishSetupRegistration(url)
            return
        }
        // Validation is pure: no Keychain, socket, Bonjour or DNS work happens
        // before the descriptor is accepted.
        let parse = PlankDrawingHandoffValidator.validateAppLink(url.absoluteString)
        switch parse {
        case let .rejected(reason):
            state = .refused(reason: reason)
        case let .accepted(descriptor):
            checkForDeclinedRegistration()
            if setupRequest != nil || registration.pending != nil { return }
            pendingHandoffURL = url
            evaluate(descriptor, desktopSessionActive: desktopSessionActive)
        }
    }

    /// Called when a desktop session ends, to honour the offer made in
    /// `deferredUntilDisconnect` without replaying anything.
    func desktopSessionChanged(_ active: Bool) {
        currentDesktopSessionActive = active
        if !active { desktopSessionEnded() }
    }

    func desktopSessionEnded() {
        currentDesktopSessionActive = false
        var current = PlankRelayKeys.relayRegistry()
        if current.desktopSessionEnded() { PlankRelayKeys.saveRelayRegistry(current) }
        registry = current
        guard let descriptor = deferredDescriptor else { return }
        deferredDescriptor = nil
        evaluate(descriptor, desktopSessionActive: false)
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

    // MARK: One-time registration approval

    /// A public URL alone can never cause an automatic return to Setup.
    func continueFromSetup(open: @MainActor (URL) async -> Bool) async {
        guard let id = automaticRequestID, registration.pending?.requestID == id else { return }
        automaticRequestID = nil
        await requestSetupRegistration(open: open)
    }

    func checkForDeclinedRegistration() {
        guard let request = setupRequest, !registration.approving,
              DrawingRegistrationReceipt.wasRemoved(request) else { return }
        cancelRegistration()
    }

    func requestSetupRegistration(open: @MainActor (URL) async -> Bool) async {
        checkForDeclinedRegistration()
        if let request = setupRequest, let deadline = setupDeadline, ContinuousClock.now < deadline {
            // Reopen the same outstanding approval rather than manufacturing
            // another grant when the user returns to PLANK before finishing.
            if !(await open(request.url())) { enrollmentStatus = "Couldn’t open AVP Relay. Check that it’s installed." }
            return
        }
        guard !registration.approving, setupRequest == nil,
              let descriptor = registration.pending, let url = pendingHandoffURL,
              case let .accepted(parsed) = PlankDrawingHandoffValidator.validateAppLink(url.absoluteString),
              parsed == descriptor,
              let handoff = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value else { return }
        var created: DrawingRegistrationRequest?
        do {
            let privateKey = try PlankRelayKeys.clientPrivateKey()
            var publicKey = [UInt8](repeating: 0, count: 32)
            guard privateKey.withUnsafeBytes({ bytes in
                pltr_noise_public_key(bytes.bindMemory(to: UInt8.self).baseAddress, &publicKey)
            }) == 0 else { throw PlankRelayError.crypto }
            let request = try DrawingRegistrationRequest(
                requestID: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
                clientIdentity: Data(publicKey).hexadecimalText, handoff: handoff)
            try DrawingRegistrationReceipt.create(request)
            created = request
            setupRequest = request; setupDeadline = .now + .seconds(120)
            enrollmentStatus = "Choose Allow PLANK Vision in AVP Relay."
            guard await open(request.url()) else { throw DrawingRegistrationError.setupUnavailable }
            // A receipt/callback arriving after this deadline cannot create a
            // pin. This task owns no socket and no tablet capture.
            guard setupRequest == request, !registration.approving else { return }
            enrollmentTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(120))
                guard !Task.isCancelled, let self, self.setupRequest == request else { return }
                DrawingRegistrationReceipt.remove(request)
                self.setupRequest = nil; self.setupDeadline = nil
                self.enrollmentStatus = "Registration expired. Try again when you’re ready."
            }
        } catch {
            if let request = created {
                DrawingRegistrationReceipt.remove(request)
                guard setupRequest == request else { return }
                enrollmentTask?.cancel()
                setupRequest = nil; setupDeadline = nil
            }
            enrollmentStatus = error.localizedDescription
        }
    }

    private func finishSetupRegistration(_ url: URL) {
        do {
            let reply = try DrawingRegistrationRequest.parse(url, reply: true)
            guard let pending = setupRequest, reply == pending,
                  let deadline = setupDeadline, ContinuousClock.now < deadline,
                  !registration.approving, let descriptor = registration.beginApproval() else {
                throw DrawingRegistrationError.expired
            }
            // URLs cannot vouch for Setup approval. The protected receipt
            // must match the exact outstanding Client request first.
            do { try DrawingRegistrationReceipt.requireApproved(reply) }
            catch {
                _ = registration.finish(relayKey: nil)
                _ = registration.offer(descriptor)
                throw error
            }
            enrollmentTask?.cancel()
            enrollmentStatus = "Verifying the Relay’s drawing connection…"
            enrollmentTask = Task { [weak self] in
                guard let self else { return }
                defer {
                    DrawingRegistrationReceipt.remove(reply)
                    self.setupRequest = nil; self.setupDeadline = nil
                    self.enrollmentTask = nil
                }
                do {
                    let verified = try await PlankRelayEnrollmentProof.prove(reply, descriptor: descriptor)
                    try Task.checkCancellation()
                    guard !self.registration.cancelRequested, self.setupRequest == reply,
                          ContinuousClock.now < deadline,
                          let pin = Data(hexadecimal: verified), pin.count == 32 else {
                        throw DrawingRegistrationError.expired
                    }
                    let account = PlankDrawingIdentityAccounts.identityAccount(verified)
                    if let previous = try PlankRelayKeys.read(account), previous != pin {
                        throw DrawingRegistrationError.invalidRequest
                    }
                    try PlankRelayKeys.write(pin, account: account)
                    guard case let .approved(approved) = self.registration.finish(relayKey: verified) else {
                        throw DrawingRegistrationError.expired
                    }
                    self.enrollmentStatus = ""
                    // Selection still honors the desktop-session boundary.
                    self.evaluate(approved, desktopSessionActive: self.currentDesktopSessionActive)
                } catch {
                    let canceled = self.registration.cancelRequested || Task.isCancelled
                    _ = self.registration.finish(relayKey: nil)
                    if !canceled { _ = self.registration.offer(descriptor) }
                    self.enrollmentStatus = error.localizedDescription + " Existing approvals were kept."
                    if canceled { self.state = .idle }
                }
            }
        } catch {
            enrollmentStatus = error.localizedDescription
        }
    }

    /// Closes the registration sheet. A running approval is canceled first;
    /// the prior selection and every approval are left exactly as they were.
    func cancelRegistration() {
        enrollmentTask?.cancel()
        if let request = setupRequest { DrawingRegistrationReceipt.remove(request) }
        setupRequest = nil; setupDeadline = nil; enrollmentStatus = ""
        automaticRequestID = nil
        registration.cancel()
        if registration.approving { return }
        if case .needsApproval = state { state = .idle }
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
        let intent = desktopSessionActive ? nil : pendingHandoffURL.flatMap {
            DrawingRegistrationReceipt.consumeOffer($0)
        }
        switch gate.evaluate(descriptor, environment: environment, repair: intent == .repair) {
        case let .verifyThenConnect(selection):
            PlankRelayKeys.storeDrawingSelection(selection)
            registry = PlankRelayKeys.relayRegistry()
            pendingHandoffURL = nil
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
            // One transient registration sheet per link; a duplicate link or a
            // link during a running approval never opens a second one.
            if registration.offer(descriptor) {
                automaticRequestID = intent == nil ? nil : descriptor.requestID
                enrollmentStatus = ""
                state = .needsApproval(name: descriptor.displayName)
            }
        }
    }
}
