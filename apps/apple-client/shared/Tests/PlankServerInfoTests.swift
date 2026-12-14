import Foundation

/// Exercise the native clients' real Foundation and Security delegates.
@main @MainActor
struct PlankServerInfoTests {
    static func main() async throws {
        let arguments = CommandLine.arguments
        let ports = try JSONDecoder().decode([String: UInt16].self, from: Data(arguments[1].utf8))
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PlankHostTrust(directory: root)
        func bookmark(_ scenario: String) -> HostBookmark {
            HostBookmark(name: "Fixture", address: "127.0.0.1", port: ports[scenario]!)
        }
        func makeClient(_ scenario: String) throws -> PlankHTTPClient {
            try PlankHTTPClient(host: bookmark(scenario), trustStore: store)
        }
        func fingerprint(_ client: PlankHTTPClient) -> String? {
            client.serverKey?.map { String(format: "%02x", $0) }.joined()
        }

        let host = bookmark("valid")
        let client = try makeClient("valid")
        defer { client.cancel() }
        async let poll = PlankHTTPClient.bookmarkStatus(host)
        let identity = try await client.fetchServerInfo()
        let status = await poll
        precondition(status.state == .online && identity.supportsAuthentication)
        precondition(fingerprint(client) == arguments[2] && client.sessionToken == nil)
        precondition(!FileManager.default.fileExists(atPath: root.path))
        // A successful public probe alone never permits credential submission.
        try await expectStaleAuthentication(client)
        try client.prepareSignIn()
        let reopened = PlankHostTrust(directory: root)
        try reopened.requireKnown(endpoint: host.endpoint, key: client.serverKey!)
        // A replacement between showing the form and pressing Return must
        // stop before the first POST, even if the connection was trusted.
        let other = Data(repeating: 1, count: 32)
        do {
            try reopened.check(endpoint: host.endpoint, key: other)
            fatalError("changed key accepted")
        } catch let change as PlankHostTrust.Change {
            try reopened.check(endpoint: host.endpoint, key: other, approval: change)
        }
        try await expectStaleAuthentication(client)

        let rejected = await PlankHTTPClient.bookmarkStatus(bookmark("weak"))
        precondition(rejected == .certificateError)
        for scenario in ["weak", "missing", "wrong"] {
            let invalid = try makeClient(scenario)
            defer { invalid.cancel() }
            do {
                _ = try await invalid.fetchServerInfo()
                fatalError("Unexpectedly accepted TLS fixture " + scenario)
            } catch PlankHTTPError.invalidCertificate {
                precondition(invalid.serverKey == nil)
            }
        }
        let redirect = try makeClient("redirect")
        defer { redirect.cancel() }
        do {
            _ = try await redirect.fetchServerInfo()
            fatalError("A redirected discovery request was accepted")
        } catch PlankHTTPError.rejected(302, _) {}

        let oversized = try makeClient("large")
        defer { oversized.cancel() }
        do {
            _ = try await oversized.fetchServerInfo()
            fatalError("An oversized server-info reply was accepted")
        } catch PlankHTTPError.invalidResponse(let reason) {
            precondition(reason.contains("too much server information"))
        }

        let mac = try makeClient("handoff")
        defer { mac.cancel() }
        _ = try await mac.fetchServerInfo()
        try mac.prepareSignIn()
        precondition(fingerprint(mac) == arguments[3])
        _ = try await mac.authenticate(username: UUID().uuidString, password: UUID().uuidString)
        precondition(fingerprint(mac) == arguments[3] && mac.serverCertificateSHA256 == arguments[4])
        try reopened.requireKnown(endpoint: bookmark("handoff").endpoint, key: mac.serverKey!)

        precondition(mac.macHost)
        var destination = bookmark("handoff")
        destination.spatialDisplaySize = .fullHD
        var waits = 0
        let (topology, launch) = try await mac.launchMac(destination, mtu: 1344, onDisplayWait: { waits += 1 })
        precondition(waits == 1)
        precondition(topology.outputs.count == 1 && topology.desktopWidth == 1920 && topology.desktopHeight == 1080)
        precondition(launch.video.profile == .apple444 && launch.macDesktop && launch.udpPayloadMTU == 1344)
        precondition(launch.certificateSHA256 == arguments[4] && launch.wake != nil)
        print("Mac Host HTTPS negotiation, full-range BT.709, leaf pin, MTU and recovery grant passed.")

        for (scenario, status) in [("negotiate-busy", 503), ("display-expired", 401),
                                   ("display-conflict", 409), ("launch-busy", 503)] {
            let session = try makeClient(scenario)
            defer { session.cancel() }
            _ = try await session.fetchServerInfo()
            try session.prepareSignIn()
            _ = try await session.authenticate(username: UUID().uuidString, password: UUID().uuidString)
            var host = bookmark(scenario)
            host.spatialDisplaySize = .fullHD
            do {
                _ = try await session.launchMac(host, mtu: 1344,
                    confirmTakeover: { fatalError("unrelated conflict offered a transfer") },
                    onDisplayWait: { fatalError("unexpected display retry") })
                fatalError("accepted rejected Mac request")
            } catch let PlankHTTPError.rejected(code, _) {
                precondition(code == status)
            }
        }
        print("Mac display retry with one sign-in, conflicts, expiry and single launch passed.")

        let expired = PlankSessionTakeover(workstation: "Test", timeout: .zero)
        expired.approve()
        do {
            try await expired.wait()
            fatalError("expired takeover succeeded")
        } catch PlankTakeoverFailure.expired {}
        let closing = PlankSessionTakeover(workstation: "Test")
        let wait = Task { try await closing.wait() }
        await Task.yield()
        wait.cancel()
        closing.approve()
        do {
            try await wait.value
            fatalError("closed window approved takeover")
        } catch is CancellationError {}

        for scenario in ["transfer", "cancel", "changed", "denied", "no-consent", "malformed", "zero",
                         "missing-id", "wrong-conflict", "trust-changed", "busy-again"] {
            let session = try makeClient(scenario)
            defer { session.cancel() }
            _ = try await session.fetchServerInfo()
            try session.prepareSignIn()
            _ = try await session.authenticate(username: UUID().uuidString, password: UUID().uuidString)
            var target = bookmark(scenario)
            target.spatialDisplaySize = .fullHD
            let endpoint = target.endpoint
            var prompts = 0
            let confirm: PlankConfirmTakeover = {
                prompts += 1
                precondition(prompts == 1)
                if scenario == "cancel" { throw CancellationError() }
                if scenario == "trust-changed" {
                    do {
                        try store.check(endpoint: endpoint, key: other)
                        fatalError("unexpected trust")
                    } catch let change as PlankHostTrust.Change {
                        try store.check(endpoint: endpoint, key: other, approval: change)
                    }
                }
                let request = PlankSessionTakeover(workstation: "Test")
                request.approve()
                try await request.wait()
            }
            do {
                let (_, token) = try await session.launchMac(target, mtu: 1344,
                    confirmTakeover: scenario == "no-consent" ? nil : confirm)
                precondition(scenario == "transfer" && token.macDesktop && token.udpPayloadMTU == 1344)
            } catch is CancellationError {
                precondition(scenario == "cancel")
            } catch PlankTakeoverFailure.changed {
                precondition(scenario == "changed" || scenario == "busy-again")
            } catch PlankTakeoverFailure.denied {
                precondition(scenario == "denied")
            } catch PlankHostTrust.Failure.stale {
                precondition(scenario == "trust-changed")
            } catch PlankHTTPError.rejected(409, _) {
                precondition(["no-consent", "malformed", "zero", "missing-id", "wrong-conflict"].contains(scenario))
            }
            let expected = ["transfer", "cancel", "changed", "denied", "trust-changed", "busy-again"].contains(scenario)
            precondition(prompts == (expected ? 1 : 0))
        }
        print("Mac takeover requires a fresh decision, matching stream ID and unchanged Host trust.")

        for scenario in ["linux-transfer", "linux-cancel", "linux-no-consent",
                         "linux-unsupported", "linux-stale", "linux-denied"] {
            let session = try makeClient(scenario)
            defer { session.cancel() }
            _ = try await session.fetchServerInfo()
            try session.prepareSignIn()
            _ = try await session.authenticate(username: UUID().uuidString, password: UUID().uuidString)
            var prompts = 0
            let confirm: PlankConfirmTakeover = {
                prompts += 1
                if scenario == "linux-cancel" { throw CancellationError() }
            }
            let topology = PlankTopology(schemaVersion: 13,
                featureFlags: scenario == "linux-unsupported" ? 0x70000 : 0x78000, generation: "fixture",
                desktopWidth: 1920, desktopHeight: 1080, layout: .init(kind: "single", virtualModes: []))
            do {
                let token = try await session.launchDesktop(topology: topology, applicationID: 1,
                    frameRate: 60, presentation: .combinedWindow, udpPayloadMTU: 1344,
                    playAudioOnHost: false, video: .standard(mac: false),
                    confirmTakeover: scenario == "linux-no-consent" ? nil : confirm)
                precondition(scenario == "linux-transfer" && !token.macDesktop)
            } catch is CancellationError {
                precondition(scenario == "linux-cancel")
            } catch PlankTakeoverFailure.unavailable {
                precondition(scenario == "linux-unsupported")
            } catch PlankTakeoverFailure.denied {
                precondition(scenario == "linux-denied")
            } catch PlankHTTPError.rejected(409, _) {
                precondition(["linux-stale", "linux-no-consent"].contains(scenario))
            }
            precondition(prompts == (["linux-transfer", "linux-cancel", "linux-denied"].contains(scenario) ? 1 : 0))
        }
        print("Linux transfer requires a negotiated, active launch conflict and interactive approval.")

        let launchMac = launch
        for scenario in ["greeter-ok", "greeter-rotated"] {
            let session = try makeClient(scenario)
            defer { session.cancel() }
            _ = try await session.fetchServerInfo()
            try session.prepareSignIn()
            let username = UUID().uuidString, password = UUID().uuidString
            _ = try await session.authenticate(username: username, password: password)
            let budget = PlankSessionStartupDeadline(now: .now, waitingForRelease: false)
            var pending: PlankStartupSignIn? = .init(username: username, password: password, budget: budget)
            do {
                _ = try await session.fetchTopology()
                fatalError("Expected the display worker to be replaced before login")
            } catch PlankHTTPError.rejected(401, _) {}
            let setup = try PlankStartupSignIn.claim(&pending, for: .displaySetup, at: .now)
            let login = try await session.refreshAuthentication(username: setup.username, password: setup.password)
            let topology = PlankTopology(schemaVersion: 13, featureFlags: 0x70000, generation: "fixture",
                desktopWidth: 1920, desktopHeight: 1080, layout: .init(kind: "single", virtualModes: []))
            let launch = try await session.launchDesktop(topology: topology, applicationID: 1,
                frameRate: 60, presentation: .combinedWindow, udpPayloadMTU: 1344,
                playAudioOnHost: false, video: .standard(mac: false))
            guard let greeter = PlankLinuxGreeter(authentication: login, features: topology.featureFlags,
                                                  launch: launch) else { fatalError("Missing greeter identity") }
            precondition(PlankLinuxGreeter(authentication: login, features: 0x10000, launch: launch) == nil)
            precondition(PlankLinuxGreeter(authentication: login, features: 0x70000, launch: launchMac) == nil)
            pending?.reachedGreeter()
            // Original worker, a 503, a replacement still starting video, then ready.
            try await budget.waitForReplacement(pause: .zero) {
                try await session.desktopWorkerReady(after: greeter)
            }
            do {
                let desktop = try PlankStartupSignIn.claim(&pending, for: .desktopHandoff, at: .now)
                precondition(pending == nil && desktop.budget.deadline == budget.deadline)
                let user = try await session.refreshAuthentication(username: desktop.username, password: desktop.password)
                precondition(scenario == "greeter-ok" && user.desktopStage == "user")
                precondition(PlankLinuxGreeter(authentication: user, features: 0x70000, launch: launch) == nil)
            } catch PlankHTTPError.invalidCertificate {
                precondition(scenario == "greeter-rotated" && session.sessionToken == nil)
            }
        }
        print("Linux display change followed by greeter handoff, credential-free polling and strict leaf binding passed.")

        let swapped = try makeClient("swapped")
        defer { swapped.cancel() }
        _ = try await swapped.fetchServerInfo()
        try swapped.prepareSignIn()
        do {
            _ = try await swapped.authenticate(username: UUID().uuidString, password: UUID().uuidString)
            fatalError("A different machine received the challenge response")
        } catch PlankHTTPError.invalidCertificate {
            precondition(swapped.sessionToken == nil && fingerprint(swapped) == arguments[2])
        }
        // The desktop is still active when the transport dies. Both Hosts may
        // report a temporary failure, then busy, before granting a fresh token.
        for scenario in ["linux-resume", "mac-resume", "changed-resume"] {
            let session = try makeClient(scenario)
            defer { session.cancel() }
            _ = try await session.fetchServerInfo()
            precondition(session.macHost == (scenario == "mac-resume"))
            try session.prepareSignIn()
            let ticket = scenario == "mac-resume" ? Data(repeating: 3, count: 32).base64EncodedString()
                                                  : String(repeating: "a", count: 64)
            var state = PlankSessionRecovery()
            state.begin(PlankWakeProof().grant(ticket: ticket))
            precondition(state.lost(now: .now))
            let grant = state.take(now: .now)!
            do {
                let response = try await PlankSessionRecovery.exchange(until: .now.advanced(by: .seconds(10))) {
                    try await session.redeem(grant)
                }
                precondition(scenario != "changed-resume" && response.sessionToken == session.sessionToken)
            } catch PlankHTTPError.invalidCertificate {
                precondition(scenario == "changed-resume" && session.sessionToken == nil)
            }
        }
        print("Active session recovery over HTTPS passed for both Host ticket formats and a changed key.")
        print("Native HTTPS polling, enrollment, persistent pins, worker rotation, key refusal and response limits passed.")
    }

    private static func expectStaleAuthentication(_ client: PlankHTTPClient) async throws {
        do {
            _ = try await client.authenticate(username: UUID().uuidString, password: UUID().uuidString)
            fatalError("An unverified connection reached authentication")
        } catch PlankHostTrust.Failure.stale {}
    }
}
