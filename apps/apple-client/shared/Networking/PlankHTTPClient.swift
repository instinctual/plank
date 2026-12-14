import Foundation
import CryptoKit
import Security

private final class PlankTrustDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var pinnedKey: Data?
    private var leafHash: String?
    private var requiredLeaf: String?
    private var refusedTrust = false
    var certificateSHA256: String? { lock.withLock { leafHash } }
    var rejectedCertificate: Bool { lock.withLock { refusedTrust } }
    private let server: String
    private let port: Int

    init(url: URL) {
        server = url.host(percentEncoded: false) ?? ""
        port = url.port ?? 443
    }

    var identity: Data? {
        lock.withLock { pinnedKey }
    }

    // Linux uses the same leaf for HTTPS and QUIC. Enforce it on every new
    // handshake, including a fresh connection between the probe and PAM.
    func bindLinuxLeaf(_ hash: String) throws {
        try lock.withLock {
            guard !refusedTrust, leafHash == hash else { throw PlankHTTPError.invalidCertificate }
            requiredLeaf = hash
        }
    }

    // Never forward an authentication body or bearer token to a redirect.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    // Async byte delivery can route a challenge to the task delegate. Use
    // exactly the session's certificate checks and pin on both paths.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              challenge.protectionSpace.host.caseInsensitiveCompare(server) == .orderedSame,
              challenge.protectionSpace.port == port,
              let trust = challenge.protectionSpace.serverTrust,
              let peer = Self.identity(for: trust) else {
            lock.withLock { refusedTrust = true }
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        let accepted = lock.withLock {
            if let requiredLeaf, requiredLeaf != peer.leafHash {
                refusedTrust = true
                return false
            }
            if let pinnedKey, pinnedKey != peer.machineKey {
                refusedTrust = true
                return false
            }
            pinnedKey = peer.machineKey
            leafHash = peer.leafHash
            return true
        }
        guard accepted else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    // Linux and the Mac login screen present the machine certificate alone.
    // A Mac desktop presents a server certificate signed directly by that
    // machine. Pin the machine across logins and the actual leaf for QUIC.
    private static func identity(for trust: SecTrust) -> (machineKey: Data, leafHash: String)? {
        guard SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              (1...2).contains(chain.count), let leaf = chain.first, let machine = chain.last,
              let issuer = SecCertificateCopyNormalizedIssuerSequence(machine),
              let subject = SecCertificateCopyNormalizedSubjectSequence(machine),
              CFEqual(issuer, subject),
              let machineKey = validKey(machine),
              let bytes = SecKeyCopyExternalRepresentation(machineKey, nil) else { return nil }

        let policy: SecPolicy
        if chain.count == 2 {
            // The Host's fixed worker profile names the PLANK service, even
            // when a bookmark reaches it through a different DNS name.
            guard let leafIssuer = SecCertificateCopyNormalizedIssuerSequence(leaf),
                  CFEqual(leafIssuer, subject), validKey(leaf) != nil else { return nil }
            policy = SecPolicyCreateSSL(true, "plank-host" as CFString)
        } else {
            policy = SecPolicyCreateBasicX509()
        }
        guard SecTrustSetPolicies(trust, policy) == errSecSuccess,
              SecTrustSetAnchorCertificates(trust, [machine] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil),
              let verified = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              verified.count == chain.count,
              zip(verified, chain).allSatisfy({ CFEqual($0.0, $0.1) }) else { return nil }
        let hash = SHA256.hash(data: SecCertificateCopyData(leaf) as Data)
            .map { String(format: "%02x", $0) }.joined()
        return (PlankHostTrust.fingerprint(rsaPublicKey: bytes as Data), hash)
    }

    private static func validKey(_ certificate: SecCertificate) -> SecKey? {
        let now = CFAbsoluteTimeGetCurrent()
        guard let start = SecCertificateCopyNotValidBeforeDate(certificate),
              let end = SecCertificateCopyNotValidAfterDate(certificate),
              CFDateGetAbsoluteTime(start) <= now, now < CFDateGetAbsoluteTime(end),
              let key = SecCertificateCopyKey(certificate),
              let attributes = SecKeyCopyAttributes(key) as? [CFString: Any],
              attributes[kSecAttrKeyType] as? String == kSecAttrKeyTypeRSA as String,
              let bits = attributes[kSecAttrKeySizeInBits] as? Int, bits >= 3072 else { return nil }
        return key
    }
}

private final class AppListParser: NSObject, XMLParserDelegate {
    private(set) var applications: [PlankApplication] = []
    private var title: String?
    private var identifier: Int?
    private var currentElement: String?
    private var currentText = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        if elementName == "App" {
            title = nil
            identifier = nil
        }
        currentElement = elementName
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        let value = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if elementName == "AppTitle" { title = value }
        if elementName == "ID" { identifier = Int(value) }
        if elementName == "App", let title, let identifier {
            applications.append(PlankApplication(id: identifier, title: title))
        }
        currentElement = nil
        currentText = ""
    }
}

private final class ServerInfoParser: NSObject, XMLParserDelegate {
    private(set) var values: [String: String] = [:]
    private(set) var statusCode: Int?
    private(set) var statusMessage = ""

    private var currentElement: String?
    private var currentText = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "root" {
            statusCode = Int(attributeDict["status_code"] ?? "")
            statusMessage = attributeDict["status_message"] ?? ""
        }
        currentElement = elementName
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if currentElement == elementName {
            // Occupancy and the public account name require an exact match.
            let exact = elementName == "PlankOccupied" || elementName == "PlankSessionUser"
            values[elementName] = exact ? currentText : currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        currentElement = nil
        currentText = ""
    }
}

final class PlankHTTPClient: @unchecked Sendable {
    private let baseURL: URL
    private let session: URLSession
    private let trust: PlankTrustDelegate
    private let endpoint: String
    private let trustStore: PlankHostTrust
    var serverKey: Data? { trust.identity }
    var serverCertificateSHA256: String? { trust.certificateSHA256 }

    func cancel() { session.invalidateAndCancel() }

    private(set) var identity: PlankHostIdentity?
    private(set) var sessionToken: String?
    private var supportsSessionRecovery = false
    private(set) var macHost = false

    // The editor uses public information only as a hint. Trust and format
    // validation still happen on the real connection before sign-in.
    static func discoverMac(_ host: HostBookmark) async throws -> Bool {
        let probe = try PlankHTTPClient(host: host)
        defer { probe.cancel() }
        let identity = try await probe.fetchServerInfo()
        guard identity.supportsAuthentication else { throw PlankHTTPError.invalidResponse("Unknown workstation.") }
        return probe.macHost
    }

    // Never reuse a sign-in session or send credentials during a bookmark poll.
    static func bookmarkStatus(_ host: HostBookmark) async -> PlankBookmarkStatus {
        do {
            let probe = try PlankHTTPClient(host: host, polling: true)
            defer { probe.cancel() }
            let fields = try await probe.serverInfoFields()
            guard let key = probe.serverKey,
                  try PlankHostTrust.standard.matchesIfKnown(endpoint: host.endpoint, key: key)
            else { return .identityChanged }
            return PlankBookmarkStatus(fields: fields)
        } catch PlankHTTPError.invalidCertificate {
            return .certificateError
        } catch is PlankHostTrust.Failure {
            return .identityChanged
        } catch {
            return .offline
        }
    }

    init(host: HostBookmark, polling: Bool = false, trustStore: PlankHostTrust = .standard) throws {
        self.endpoint = host.endpoint
        self.trustStore = trustStore
        var components = URLComponents()
        components.scheme = "https"
        components.host = host.address.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        components.port = Int(host.port)
        guard let url = components.url else {
            throw PlankHTTPError.invalidAddress
        }
        baseURL = url
        trust = PlankTrustDelegate(url: url)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = polling ? 2 : 5
        configuration.timeoutIntervalForResource = polling ? 2 : 10
        if polling { configuration.urlCredentialStorage = nil }
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.httpAdditionalHeaders = ["Connection": "close"]
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv13
        configuration.tlsMaximumSupportedProtocolVersion = .TLSv13
        session = URLSession(
            configuration: configuration,
            delegate: trust,
            delegateQueue: nil
        )
    }

    deinit {
        session.invalidateAndCancel()
    }

    private func serverInfoFields() async throws -> [String: String] {
        let request = URLRequest(url: baseURL.appending(path: "serverinfo"))
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request, delegate: trust)
        } catch {
            throw requestFailure(error)
        }
        guard trust.identity != nil else { throw PlankHTTPError.invalidCertificate }
        try validateHTTP(response)
        // A saved endpoint may no longer be a PLANK Host. Bound the public
        // discovery reply before giving it to the metadata parser.
        var data = Data()
        for try await byte in bytes {
            guard data.count < 64 * 1024 else {
                throw PlankHTTPError.invalidResponse("The Host returned too much server information.")
            }
            data.append(byte)
        }
        try Task.checkCancellation()
        let parserDelegate = ServerInfoParser()
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate
        guard parser.parse(), let statusCode = parserDelegate.statusCode else {
            throw PlankHTTPError.invalidResponse("The Host returned malformed server information.")
        }
        guard statusCode == 200 else {
            throw PlankHTTPError.rejected(statusCode, parserDelegate.statusMessage)
        }

        return parserDelegate.values
    }

    // A trust rejection is terminal even when Foundation reports it as a
    // dropped connection. Only a network failure may enter the retry loop.
    private func requestFailure(_ error: any Error) -> any Error {
        if Task.isCancelled { return CancellationError() }
        if trust.rejectedCertificate || Self.certificateFailure(error) {
            return PlankHTTPError.invalidCertificate
        }
        return error
    }

    private static func certificateFailure(_ error: any Error) -> Bool {
        guard let failure = error as? URLError else { return false }
        switch failure.code {
        case .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return true
        default:
            return false
        }
    }

    func fetchServerInfo() async throws -> PlankHostIdentity {
        let values = try await serverInfoFields()
        let hostIdentity = PlankHostIdentity(
            name: values["hostname"].flatMap { $0.isEmpty ? nil : $0 } ?? "PLANK Host",
            uniqueID: values["uniqueid"] ?? "",
            version: values["PlankHostVersion"] ?? values["appversion"] ?? "",
            supportsAuthentication: values["PlankAuth"] == "1"
        )
        supportsSessionRecovery = values["PlankSleepResume"] == "1"
        macHost = values["PlankFeatureFlags"] == String(PlankMacHost.flags)
        identity = hostIdentity
        return hostIdentity
    }

    /// Check the replacement without presenting a password, ticket or token.
    func desktopWorkerReady(after greeter: PlankLinuxGreeter) async throws -> Bool {
        guard !macHost, let identity, let key = serverKey else { throw PlankHTTPError.signInRequired }
        try trustStore.requireKnown(endpoint: endpoint, key: key)
        try trust.bindLinuxLeaf(greeter.certificate)
        let fields = try await serverInfoFields()
        guard try greeter.replaced(by: fields, hostID: identity.uniqueID) else { return false }
        // The Linux HTTPS listener can start before the video backend.
        // A topology request in that interval would reject the new session.
        return fields["PlankEncoderBackends"] == "nvenc-direct"
    }

    // Only the selected bookmark's explicit, still-current connection may
    // enroll or replace a machine key. Discovery never calls this method.
    @MainActor
    func prepareSignIn(approving change: PlankHostTrust.Change? = nil) throws {
        guard identity?.supportsAuthentication == true else {
            throw PlankHTTPError.invalidResponse("This Host does not advertise PLANK authentication.")
        }
        guard let key = serverKey else { throw PlankHTTPError.invalidCertificate }
        try trustStore.check(endpoint: endpoint, key: key, approval: change)
    }

    func authenticate(username: String, password: String) async throws -> PlankAuthentication {
        guard !username.isEmpty, sessionToken == nil else {
            throw PlankHTTPError.invalidResponse("The authentication request is no longer valid.")
        }

        var response = try await postAuthentication(
            path: "start",
            body: ["username": username]
        )

        for _ in 0..<16 {
            guard let state = response["state"] as? String else {
                throw PlankHTTPError.invalidResponse("The Host returned an invalid authentication response.")
            }

            switch state {
            case "authenticated":
                guard let token = response["session_token"] as? String, !token.isEmpty else {
                    throw PlankHTTPError.invalidResponse("Authentication returned no session token.")
                }
                sessionToken = token
                return PlankAuthentication(
                    sessionToken: token,
                    desktopStage: response["desktop_stage"] as? String ?? ""
                )
            case "denied":
                throw PlankHTTPError.rejected(401, "The username or password was not accepted.")
            case "busy":
                throw PlankHTTPError.rejected(503, "The Host is busy. Please try again shortly.")
            case "challenge":
                guard let conversationID = response["conversation_id"] as? String,
                      let messages = response["messages"] as? [[String: Any]] else {
                    throw PlankHTTPError.invalidResponse("The Host returned an invalid sign-in challenge.")
                }
                let answers = try messages.map { message -> String in
                    switch message["style"] as? Int {
                    case 1: return password
                    case 2: return username
                    case 3, 4: return ""
                    default:
                        throw PlankHTTPError.invalidResponse("The Host requested an unsupported sign-in prompt.")
                    }
                }
                response = try await postAuthentication(
                    path: "respond",
                    body: ["conversation_id": conversationID, "responses": answers]
                )
            default:
                throw PlankHTTPError.invalidResponse("The Host returned an unknown authentication state.")
            }
        }

        throw PlankHTTPError.invalidResponse("The Host sign-in exceeded its challenge limit.")
    }

    // Keep the URLSession's certificate pin when a replacement display worker
    // invalidates its in-memory bearer token. A fresh HTTP client would trust a
    // new certificate before resending credentials.
    func refreshAuthentication(username: String, password: String) async throws -> PlankAuthentication {
        sessionToken = nil
        return try await authenticate(username: username, password: password)
    }

    func fetchTopology() async throws -> PlankTopology {
        let data = try await authorizedRequest(path: "plank/topology")
        return try PlankTopologyDecoder.decode(data)
    }

    func fetchApplications() async throws -> [PlankApplication] {
        let data = try await authorizedRequest(path: "applist")
        let delegate = AppListParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), !delegate.applications.isEmpty else {
            throw PlankHTTPError.invalidResponse("The Host returned no launchable applications.")
        }
        return delegate.applications
    }

    func launchDesktop(
        topology: PlankTopology,
        applicationID: Int,
        frameRate: Int,
        presentation: PlankDesktopPresentation,
        udpPayloadMTU: UInt32,
        playAudioOnHost: Bool,
        video: PlankVideoSelection,
        confirmTakeover: PlankConfirmTakeover? = nil
    ) async throws -> PlankLaunchCredentials {
        guard !video.profile.apple, video.capture.profiles.contains(video.profile) else {
            throw PlankHTTPError.invalidResponse("Choose a Linux capture source and encoding profile.")
        }
        var query: [URLQueryItem] = [
            .init(name: "appid", value: String(applicationID)),
            .init(name: "mode", value: "\(topology.desktopWidth)x\(topology.desktopHeight)x\(frameRate)"),
            .init(name: "additionalStates", value: "1"),
            .init(name: "hdrMode", value: video.profile.tenBit ? "1" : "0"),
            .init(name: "clientHdrCapVersion", value: "0"),
            .init(name: "clientHdrCapSupportedFlagsInUint32", value: "0"),
            .init(name: "clientHdrCapMetaDataId", value: "1"),
            .init(name: "clientHdrCapDisplayData", value: "0x0x0x0x0x0x0x0x0x0x0"),
            .init(name: "localAudioPlayMode",
                  value: PlankAudioPreferences.localAudioPlayMode(playOnHost: playAudioOnHost)),
            .init(name: "surroundAudioInfo", value: "196610"),
            .init(name: "remoteControllersBitmap", value: "0"),
            .init(name: "gcmap", value: "0"),
            .init(name: "gcpersist", value: "0"),
            .init(name: "plankProtocolVersion", value: String(topology.schemaVersion)),
            .init(name: "plankFeatureFlags", value: String(topology.featureFlags)),
            .init(name: "plankDisplayMode", value: presentation.launchMode(for: topology)),
            .init(name: "plankCaptureSource", value: video.capture.rawValue),
            .init(name: "plankEncoderBackend", value: "nvenc-direct"),
            .init(name: "plankEncodingMode", value: video.profile.rawValue),
            .init(name: "plankQuicUdpPayloadMtu", value: String(udpPayloadMTU)),
            .init(name: "plankHostLayout", value: topology.layout.kind),
            .init(name: "plankTopologyGeneration", value: topology.generation),
        ]
        let proof = supportsSessionRecovery ? PlankWakeProof() : nil
        if let proof { query.append(.init(name: "plankSleepResumeV1", value: proof.challenge)) }
        query.append(contentsOf: topology.launchLayoutQuery)

        let data: Data
        let active = "PLANK workstation session is active"
        do {
            data = try await authorizedRequest(path: "launch", query: query, timeout: 120)
        } catch PlankHTTPError.rejected(409, active) {
            // A display generation change is also 409. Only this precise
            // launch conflict can invite a transfer. Never repeat its flag.
            guard let confirmTakeover else { throw PlankHTTPError.rejected(409, active) }
            guard topology.schemaVersion == 13, topology.featureFlags & 0x8000 != 0 else {
                throw PlankTakeoverFailure.unavailable
            }
            try await verifyTakeover(confirmTakeover)
            query.append(.init(name: "plankTakeover", value: "1"))
            do {
                data = try await authorizedRequest(path: "launch", query: query, timeout: 120)
            } catch PlankHTTPError.rejected(409, active) {
                throw PlankTakeoverFailure.denied
            } catch PlankHTTPError.rejected(503, "Host display layout transition is currently unavailable") {
                // The old stream retired and the display worker is changing.
                // Reuse normal display readiness without transferring again.
                throw PlankHTTPError.rejected(425, "PLANK host display transition started")
            }
        }
        let parserDelegate = ServerInfoParser()
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate
        guard parser.parse(), parserDelegate.statusCode == 200 else {
            throw PlankHTTPError.rejected(
                parserDelegate.statusCode ?? 500,
                parserDelegate.statusMessage
            )
        }
        let values = parserDelegate.values
        guard let portValue = UInt16(values["PlankTransportPort"] ?? ""), portValue > 0,
              let certificate = values["PlankTransportCertificateSha256"], certificate.count == 64,
              let token = values["PlankTransportToken"], token.count == 64,
              video.matchesLinuxReply(values),
              UInt32(values["PlankQuicUdpPayloadMtu"] ?? "") == udpPayloadMTU else {
            throw PlankHTTPError.invalidResponse("The Host returned invalid streaming credentials.")
        }
        return PlankLaunchCredentials(
            transportPort: portValue,
            certificateSHA256: certificate,
            transportToken: token,
            udpPayloadMTU: udpPayloadMTU,
            video: video,
            wake: proof?.grant(ticket: values["PlankWakeTicket"]),
            workerInstance: PlankLinuxGreeter.workerID(values["PlankWorkerInstance"])
        )
    }

    private func verifyTakeover(_ confirm: PlankConfirmTakeover) async throws {
        try Task.checkCancellation()
        guard let token = sessionToken, let key = serverKey else { throw PlankHTTPError.signInRequired }
        try await confirm()
        try Task.checkCancellation()
        guard sessionToken == token, serverKey == key else { throw PlankTakeoverFailure.changed }
        try trustStore.requireKnown(endpoint: endpoint, key: key)
    }

    private struct ActiveMacSession: Error {
        let id: String

        init?(_ data: Data) {
            guard data.count <= 4096,
                  let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  reply["state"] as? String == "conflict", reply["error"] as? String == "session_active",
                  let id = reply["session_id"] as? String, id.utf8.count == 36,
                  UUID(uuidString: id)?.uuidString.lowercased() == id,
                  id != "00000000-0000-0000-0000-000000000000" else { return nil }
            self.id = id
        }
    }

    /// Mac launch uses a distinct HTTPS media agreement. In particular, the
    /// QUIC connection is already negotiated when the Host returns its token.
    func launchMac(_ host: HostBookmark, mtu: UInt32,
                   confirmTakeover: PlankConfirmTakeover? = nil,
                   onDisplayWait: @MainActor @Sendable () -> Void = {}) async throws -> (PlankTopology, PlankLaunchCredentials) {
        let video = host.videoSelection(mac: true)
        if let problem = host.videoProblem(mac: true) { throw PlankHTTPError.invalidResponse(problem) }
        let (width, height) = host.spatialDisplaySize.pixelSize
        let agreement = try await macRequest("negotiate", body: PlankMacHost.offer(video.profile))
        try PlankMacHost.validate(agreement, encoding: video.profile)
        var request = PlankMacHost.display(width: width, height: height, encoding: video.profile)
        let display: [String: Any]
        do {
            display = try await macRequest("display", body: request, onDisplayWait: onDisplayWait)
        } catch let conflict as ActiveMacSession {
            guard macHost, let confirmTakeover else {
                throw PlankHTTPError.rejected(409, "The workstation is in use by another session.")
            }
            try await verifyTakeover(confirmTakeover)
            request["takeover_session_id"] = conflict.id
            display = try await macRequest("display", body: request, onDisplayWait: onDisplayWait)
        }
        let desktop = try PlankMacHost(display, width: width, height: height,
                                          bitrate: host.videoBitrateKbps, mtu: mtu, encoding: video.profile)
        let proof = supportsSessionRecovery ? PlankWakeProof() : nil
        let reply = try await macRequest("launch", body: desktop.launchRequest(challenge: proof?.challenge))
        let token = try desktop.token(from: reply, port: host.port)
        guard let pin = serverCertificateSHA256 else { throw PlankHTTPError.invalidCertificate }
        return (desktop.topology, PlankLaunchCredentials(transportPort: host.port,
            certificateSHA256: pin, transportToken: token, udpPayloadMTU: mtu, video: video,
            wake: proof?.grant(ticket: reply["wake_ticket"] as? String)))
    }

    private func macRequest(_ operation: String, body: [String: Any],
                            onDisplayWait: @MainActor @Sendable () -> Void = {}) async throws -> [String: Any] {
        guard let sessionToken else { throw PlankHTTPError.signInRequired }
        var request = URLRequest(url: baseURL.appending(path: "plank/\(operation)"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(sessionToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        if operation == "display" { request.timeoutInterval = 10 }
        func send() async throws -> Data {
            try Task.checkCancellation()
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode
            if operation == "display" {
                if body["takeover_session_id"] != nil {
                    if status == 409 { throw PlankTakeoverFailure.changed }
                    if status == 403 { throw PlankTakeoverFailure.denied }
                    if status == 401 { throw PlankHTTPError.signInRequired }
                } else if status == 409, let conflict = ActiveMacSession(data) {
                    throw conflict
                }
            }
            if status == 409 {
                throw PlankHTTPError.rejected(409, "The workstation is in use by another session.")
            }
            try validateHTTP(response)
            return data
        }
        let data: Data
        if operation == "display" {
            data = try await PlankSessionStartupDeadline.prepareMacDisplay(waiting: onDisplayWait, request: send)
        } else {
            data = try await send()
        }
        guard data.count <= 1_048_576,
              let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlankHTTPError.invalidResponse("The Mac Host sent an invalid response.")
        }
        return reply
    }

    func redeem(_ grant: PlankWakeGrant) async throws -> PlankAuthentication? {
        let reply = try await postAuthentication(path: "wake",
            body: ["version": 1, "ticket": grant.ticket, "verifier": grant.verifier])
        if reply["state"] as? String == "busy" { return nil }
        guard reply["state"] as? String == "authenticated",
              let token = reply["session_token"] as? String, PlankWakeProof.validToken(token) else {
            throw PlankHTTPError.signInRequired
        }
        try Task.checkCancellation()
        sessionToken = token
        return PlankAuthentication(sessionToken: token, desktopStage: reply["desktop_stage"] as? String ?? "")
    }

    private func authorizedRequest(
        path: String,
        query: [URLQueryItem] = [],
        timeout: TimeInterval? = nil
    ) async throws -> Data {
        guard let sessionToken, !sessionToken.isEmpty else {
            throw PlankHTTPError.invalidResponse("The workstation session is not authenticated.")
        }
        guard var components = URLComponents(
            url: baseURL.appending(path: path),
            resolvingAgainstBaseURL: false
        ) else {
            throw PlankHTTPError.invalidAddress
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw PlankHTTPError.invalidAddress }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(sessionToken)", forHTTPHeaderField: "Authorization")
        if let timeout { request.timeoutInterval = timeout }
        let (data, response) = try await session.data(for: request)
        try validateHTTP(response)
        // The Host uses a GameStream XML status envelope (with HTTP 200) when
        // an in-memory bearer token is invalidated by a display-worker change.
        // Surface its protocol status instead of feeding XML to a JSON parser.
        if data.first(where: { ![9, 10, 13, 32].contains($0) }) == 60 {
            let status = ServerInfoParser()
            let parser = XMLParser(data: data)
            parser.delegate = status
            if parser.parse(), let code = status.statusCode, code != 200 {
                throw PlankHTTPError.rejected(code, status.statusMessage)
            }
        }
        return data
    }

    private func postAuthentication(path: String, body: [String: Any]) async throws -> [String: Any] {
        // Recheck on every leg, including a password challenge or an automatic
        // renewal after a worker transition. Never enroll from this path.
        try Task.checkCancellation()
        guard let key = serverKey, identity?.supportsAuthentication == true else {
            throw PlankHTTPError.invalidCertificate
        }
        try trustStore.requireKnown(endpoint: endpoint, key: key)
        let url = baseURL.appending(path: "plank/auth/\(path)")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: trust)
        } catch {
            throw requestFailure(error)
        }
        try validateHTTP(response)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlankHTTPError.invalidResponse("The Host returned malformed authentication data.")
        }
        return object
    }

    private func validateHTTP(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else {
            throw PlankHTTPError.invalidResponse("The Host returned no HTTP response.")
        }
        guard (200..<300).contains(response.statusCode) else {
            throw PlankHTTPError.rejected(response.statusCode, "The Host rejected the request.")
        }
    }
}
