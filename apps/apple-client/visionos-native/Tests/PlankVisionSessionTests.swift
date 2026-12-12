import Foundation

@main struct PlankVisionSessionTests {
    static func expectFailure(_ check: () throws -> Void) {
        do { try check(); fatalError("Invalid response accepted") } catch {}
    }

    @MainActor static func main() async throws {
        let now = ContinuousClock.now
        let ticket = String(repeating: "a", count: 64)
        // Same challenge vector as both Host authentication suites.
        precondition(PlankWakeProof.digest(String(repeating: "0", count: 64)) ==
                     "60e05bd1b195af2f94112fa7197a5c88289058840ce7c6df9693756bc6250f55")
        let proof = PlankWakeProof()
        precondition(proof.verifier.count == 64 && proof.challenge.count == 64)
        precondition(proof.challenge != proof.verifier && proof.verifier != PlankWakeProof().verifier)
        precondition(proof.grant(ticket: "") == nil && proof.grant(ticket: "short") == nil)
        let grant = proof.grant(ticket: ticket)!
        let macToken = Data(repeating: 5, count: 32).base64EncodedString()
        precondition(proof.grant(ticket: macToken) != nil)
        precondition(proof.grant(ticket: macToken + "\n") == nil)

        var sleep = PlankSleepRecovery()
        sleep.begin(grant)
        precondition(!sleep.lost(now: now)) // No automatic retry for an ordinary transport error.
        sleep.away(background: false, now: now)
        precondition(!sleep.foreground(now: now.advanced(by: .milliseconds(50))))
        precondition(!sleep.lost(now: now.advanced(by: .seconds(2))))
        sleep.away(background: true, now: now)
        sleep.away(background: true, now: now.advanced(by: .seconds(10)))
        precondition(sleep.deadline == now.advanced(by: .seconds(300)))
        precondition(sleep.lost(now: now.advanced(by: .seconds(11))))
        precondition(sleep.take(now: now.advanced(by: .seconds(12))) == nil)
        precondition(!sleep.foreground(now: now.advanced(by: .seconds(15))))
        precondition(sleep.take(now: now.advanced(by: .seconds(16))) == grant)
        precondition(sleep.take(now: now.advanced(by: .seconds(17))) == nil)
        sleep.begin(grant)
        sleep.away(background: true, now: now)
        precondition(sleep.foreground(now: now.advanced(by: .seconds(3))))
        precondition(sleep.lost(now: now.advanced(by: .seconds(10))))
        precondition(sleep.take(now: now.advanced(by: .seconds(10))) == grant)
        sleep.begin(grant)
        sleep.away(background: true, now: now)
        precondition(!sleep.lost(now: now.advanced(by: .seconds(300))))
        sleep = PlankSleepRecovery()
        sleep.begin(grant)
        sleep.away(background: false, now: now)
        sleep.away(background: true, now: now.advanced(by: .seconds(350)))
        precondition(sleep.lost(now: now.advanced(by: .seconds(361))))
        sleep.away(background: true, now: now.advanced(by: .seconds(410)))
        precondition(sleep.deadline == now.advanced(by: .seconds(650)))
        sleep = PlankSleepRecovery()
        sleep.begin(nil)
        sleep.away(background: true, now: now)
        precondition(!sleep.lost(now: now.advanced(by: .seconds(10))))
        sleep = PlankSleepRecovery()
        precondition(sleep.take(now: now) == nil)
        var attempts = 0
        let credential = PlankAuthentication(sessionToken: ticket, desktopStage: "desktop")
        let recovered = try await PlankSleepRecovery.exchange(until: .now.advanced(by: .seconds(5))) {
            attempts += 1
            if attempts == 1 { throw URLError(.notConnectedToInternet) }
            return attempts == 2 ? nil : credential
        }
        precondition(recovered == credential && attempts == 3)
        for code in [401, 403, 409, 426] {
            attempts = 0
            do {
                _ = try await PlankSleepRecovery.exchange(until: .now.advanced(by: .seconds(5))) {
                    attempts += 1
                    throw PlankHTTPError.rejected(code, "")
                }
                fatalError("Retried denial")
            } catch { precondition(attempts == 1) }
        }
        let active = Task { @MainActor in
            try await PlankSleepRecovery.exchange(until: .now.advanced(by: .seconds(5))) { nil }
        }
        active.cancel()
        do { _ = try await active.value; fatalError("Cancellation ignored") } catch is CancellationError {}
        try macContract(token: macToken, challenge: proof.challenge)
        print("Vision sleep ordering, expiry, cancellation, Mac launch and exact color profile passed.")
    }

    static func macContract(token: String, challenge: String) throws {
        let profile: [String: Any] = ["capture_source": "screencapturekit", "encoder_backend": "videotoolbox",
            "encoding_mode": "hevc-10-444-videotoolbox", "codec": "hevc", "profile": "rext",
            "bit_depth": 10, "chroma": "4:4:4", "matrix": "bt709", "range": "full",
            "rgb_identity": false, "primaries": "bt709", "transfer": "srgb"]
        let capture: [String: Any] = ["id": "test", "width": 5120, "height": 2160,
            "logical_bounds": ["x": 0, "y": 0, "width": 5120, "height": 2160], "encoding_profile": profile]
        let values: [String: Any] = ["schema_version": 13, "feature_flags": 7897201,
            "generation": UUID().uuidString.lowercased(), "capture": capture]
        func decode(_ object: [String: Any]) throws -> PlankMacDesktop {
            let wire = try JSONSerialization.data(withJSONObject: object)
            let decoded = try JSONSerialization.jsonObject(with: wire) as! [String: Any]
            return try PlankMacDesktop(decoded, width: 5120, height: 2160, bitrate: 50000, mtu: 1344)
        }
        let mac = try decode(values)
        precondition(mac.topology.outputs.count == 1 && mac.topology.desktopWidth == 5120)
        let changed = profile.merging(["matrix": "identity"]) { _, new in new }
        var invalid = values
        invalid["capture"] = capture.merging(["encoding_profile": changed]) { _, new in new }
        expectFailure { _ = try decode(invalid) }
        var agreement = PlankMacDesktop.offer
        let offers = agreement["features"] as! [String: [[String: Any]]]
        agreement["features"] = offers.mapValues { $0[0] }
        agreement["launch_schema"] = 7
        try PlankMacDesktop.validate(agreement)
        agreement["required_features"] = ["desktop", "input", "camera"]
        expectFailure { try PlankMacDesktop.validate(agreement) }
        var reply = mac.launchRequest(challenge: challenge)
        precondition(reply.removeValue(forKey: "sleep_resume_v1") as? String == challenge)
        reply["capture"] = capture
        reply["state"] = "connecting"
        reply["transport_token"] = token
        reply["udp_port"] = 28989
        let wire = try JSONSerialization.data(withJSONObject: reply)
        let received = try JSONSerialization.jsonObject(with: wire) as! [String: Any]
        let parsed = try mac.token(from: received, port: 28989)
        precondition(parsed == token)
        expectFailure { _ = try mac.token(from: received, port: 29000) }
        reply["max_udp_payload_size"] = 1220
        expectFailure { _ = try mac.token(from: reply, port: 28989) }
    }
}
