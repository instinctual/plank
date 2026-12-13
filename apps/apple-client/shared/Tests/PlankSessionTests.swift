import Foundation

@main struct PlankSessionTests {
    static func expectFailure(_ check: () throws -> Void) {
        do { try check(); fatalError("Invalid response accepted") } catch {}
    }

    @MainActor static func main() async throws {
        let now = ContinuousClock.now
        let login = PlankAuthentication(sessionToken: "fixture", desktopStage: "greeter")
        var launch = PlankLaunchCredentials(transportPort: 1, certificateSHA256: String(repeating: "b", count: 64),
            transportToken: "fixture", udpPayloadMTU: 1344, video: .standard(mac: false))
        precondition(PlankLinuxGreeter(authentication: login, features: 0x70000, launch: launch) == nil)
        let firstWorker = UUID()
        launch.workerInstance = firstWorker
        let greeter = PlankLinuxGreeter(authentication: login, features: 0x70000, launch: launch)!
        var fields = ["uniqueid": "fixture", "PlankAuth": "1", "PlankFeatureFlags": "458752",
                      "PlankWorkerInstance": firstWorker.uuidString.lowercased()]
        let unchanged = try greeter.replaced(by: fields, hostID: "fixture")
        precondition(!unchanged)
        fields["PlankWorkerInstance"] = UUID().uuidString
        let replaced = try greeter.replaced(by: fields, hostID: "fixture")
        precondition(replaced)
        expectFailure { _ = try greeter.replaced(by: fields, hostID: "other") }
        for invalid in ["", "invalid", "00000000-0000-0000-0000-000000000000"] {
            fields["PlankWorkerInstance"] = invalid
            expectFailure { _ = try greeter.replaced(by: fields, hostID: "fixture") }
        }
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

        for value in [grant, proof.grant(ticket: macToken)!] {
            var live = PlankSessionRecovery()
            live.begin(value)
            precondition(live.active && !live.waiting && live.deadline == nil)
            // Loss while using the desktop, without ever taking off the headset.
            precondition(live.lost(now: now))
            precondition(live.waiting && live.deadline == now.advanced(by: .seconds(300)))
            precondition(!live.lost(now: now.advanced(by: .seconds(1))))
            precondition(live.take(now: now) == value && live.take(now: now) == nil)
            live.away(background: true, now: now.advanced(by: .seconds(10)))
            precondition(!live.foreground(now: now.advanced(by: .seconds(12))))
            precondition(live.deadline == now.advanced(by: .seconds(300)))
            let message = live.signInMessage(now: now.advanced(by: .seconds(300)))
            precondition(message.contains("five minutes") && !message.contains("away"))

            // A successful relaunch gets a new ticket. An unrelated old focus
            // change must not shorten the next network recovery period.
            live.begin(value)
            precondition(!live.waiting && live.deadline == nil)
            live.away(background: true, now: now)
            precondition(live.foreground(now: now.advanced(by: .seconds(2))))
            precondition(live.lost(now: now.advanced(by: .seconds(410))))
            precondition(live.deadline == now.advanced(by: .seconds(710)))
            precondition(live.take(now: now.advanced(by: .seconds(710))) == nil)
        }

        // Focus can change between sending the proof and receiving the reply.
        for offset: Int in [0, 290] {
            var state = PlankSessionRecovery()
            state.begin(grant)
            precondition(state.lost(now: now))
            let request = now.advanced(by: .seconds(offset))
            precondition(state.take(now: request) == grant)
            state.away(background: false, now: request)
            let setup = PlankAuthentication(sessionToken: "setup", desktopStage: "desktop")
            state.redeemed(setup, requestedAt: request)
            let end = now.advanced(by: .seconds(min(300, offset + 30)))
            precondition(state.deadline == end && state.setupReady)
            precondition(state.launchWhenActive(now: request) == nil)
            _ = state.foreground(now: request.advanced(by: .seconds(1)))
            precondition(state.take(now: request) == nil)
            var expired = state
            precondition(expired.launchWhenActive(now: end) == nil)
            precondition(expired.signInMessage(now: end).contains("approval expired"))
            precondition(state.launchWhenActive(now: request.advanced(by: .seconds(1))) == setup)
            precondition(state.launchWhenActive(now: request) == nil)
        }

        var sleep = PlankSessionRecovery()
        precondition(!sleep.lost(now: now))
        sleep.begin(grant)
        sleep.away(background: false, now: now)
        precondition(!sleep.foreground(now: now.advanced(by: .milliseconds(50))))
        precondition(sleep.lost(now: now.advanced(by: .seconds(2))))
        precondition(sleep.deadline == now.advanced(by: .seconds(302)))
        sleep.begin(grant)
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
        let timeout = "Your session timed out while you were away. Sign in again to reconnect."
        precondition(sleep.signInMessage(now: now.advanced(by: .seconds(300))) == timeout)
        // The scene can wake before the receiver reports the loss.
        precondition(sleep.foreground(now: now.advanced(by: .seconds(350))))
        precondition(sleep.signInMessage(now: now.advanced(by: .seconds(351))) == timeout)
        precondition(sleep.signInMessage(now: now.advanced(by: .seconds(370))) != timeout)
        // Alternatively the transport can expire first and the timer ends recovery.
        sleep = PlankSessionRecovery()
        sleep.begin(grant)
        sleep.away(background: true, now: now)
        precondition(sleep.lost(now: now.advanced(by: .seconds(10))))
        precondition(sleep.signInMessage(now: now.advanced(by: .seconds(20))) != timeout)
        precondition(sleep.signInMessage(now: now.advanced(by: .seconds(300))) == timeout)
        sleep = PlankSessionRecovery()
        sleep.begin(grant)
        sleep.away(background: false, now: now)
        sleep.away(background: true, now: now.advanced(by: .seconds(350)))
        precondition(sleep.lost(now: now.advanced(by: .seconds(361))))
        sleep.away(background: true, now: now.advanced(by: .seconds(410)))
        precondition(sleep.deadline == now.advanced(by: .seconds(650)))
        sleep = PlankSessionRecovery()
        sleep.begin(nil)
        sleep.away(background: true, now: now)
        precondition(!sleep.lost(now: now.advanced(by: .seconds(10))))
        precondition(sleep.signInMessage(now: now.advanced(by: .seconds(350))) != timeout)
        sleep = PlankSessionRecovery()
        precondition(sleep.take(now: now) == nil)
        var attempts = 0
        let credential = PlankAuthentication(sessionToken: ticket, desktopStage: "desktop")
        let recovered = try await PlankSessionRecovery.exchange(until: .now.advanced(by: .seconds(5))) {
            attempts += 1
            if attempts == 1 { throw URLError(.notConnectedToInternet) }
            return attempts == 2 ? nil : credential
        }
        precondition(recovered == credential && attempts == 3)
        attempts = 0
        do {
            _ = try await PlankSessionRecovery.exchange(until: .now) {
                attempts += 1
                return credential
            }
            fatalError("An expired connection was accepted")
        } catch PlankHTTPError.signInRequired { precondition(attempts == 0) }
        for code in [401, 403, 409, 426] {
            attempts = 0
            do {
                _ = try await PlankSessionRecovery.exchange(until: .now.advanced(by: .seconds(5))) {
                    attempts += 1
                    throw PlankHTTPError.rejected(code, "")
                }
                fatalError("Retried denial")
            } catch { precondition(attempts == 1) }
        }
        let active = Task { @MainActor in
            try await PlankSessionRecovery.exchange(until: .now.advanced(by: .seconds(5))) { nil }
        }
        active.cancel()
        do { _ = try await active.value; fatalError("Cancellation ignored") } catch is CancellationError {}
        print("Vision active network loss, single-use recovery, deadlines and cancellation passed.")
        try bookmarkFrameRates()
        try bookmarkProfiles()
        for encoding in [PlankVideoProfile.apple444, .apple420] {
            try macContract(token: macToken, challenge: proof.challenge, encoding: encoding)
        }
        print("Vision sleep ordering, expiry, cancellation, Mac launch and exact color profile passed.")
    }

    @MainActor static func bookmarkFrameRates() throws {
        precondition(StreamFrameRate.presets == [24, 25, 30, 48, 50, 60])
        precondition(StreamFrameRate.supported == (1...60))
        let host = HostBookmark(name: "Default", address: "workstation.example")
        precondition(host.streamFrameRate == 60)
        let suite = "plank.vision.fps.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let topology = PlankTopology(schemaVersion: 13, featureFlags: 0, generation: "test",
            desktopWidth: 1920, desktopHeight: 1080, layout: .init(kind: "single", virtualModes: []))
        var explicit = host
        explicit.port = 47989
        HostStore(defaults: defaults).add(explicit)
        precondition(HostStore(defaults: defaults).hosts.first?.port == 47989)
        for rate in [-1, 0, 1, 24, 25, 30, 37, 48, 50, 59, 60, 61, 90, 120, 240] {
            // Simulate a bookmark written before the headset limit.
            var saved = host
            saved.streamFrameRate = rate
            defaults.set(try JSONEncoder().encode([saved]), forKey: "plank.vision.hosts.v1")
            let restored = HostStore(defaults: defaults).hosts.first!
            let expected = (1...60).contains(rate) ? rate : 60
            precondition(restored.id == saved.id && restored.streamFrameRate == expected)
            precondition(restored.videoProblem(mac: false) == nil)
            precondition((restored.videoProblem(mac: true) == nil) == (expected == 60))
            let request = PlankStreamRequest.negotiation(topology: topology,
                frameRate: restored.streamFrameRate, encoderTargetKbps: restored.videoBitrateKbps)
            let video = request["video"] as! [String: Any]
            precondition(video["fps"] as? Int == expected && video["fps_x100"] as? Int == expected * 100)
        }
        print("Vision frame rates: 60 fps default, lower rates, saved bookmarks and negotiation passed.")
    }

    @MainActor static func bookmarkProfiles() throws {
        let saved = HostBookmark(name: "Default", address: "workstation.example")
        precondition(saved.videoSelection(mac: true).profile == .apple444)
        precondition(saved.videoSelection(mac: false).capture == .nvfbc)
        let suite = "plank.video.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HostStore(defaults: defaults)
        store.add(saved)
        for capture in PlankCaptureSource.allCases {
            for profile in PlankVideoProfile.allCases {
                var count = 0
                let sample = plank_vision_video_sample(capture.rawValue, profile.rawValue, Int32(profile.format), &count)
                let video = PlankVideoSelection(capture, profile)
                var bookmark = HostBookmark(name: "\(capture.rawValue)-\(profile.rawValue)", address: saved.address)
                bookmark.video = video
                let accepted = bookmark.videoProblem(mac: profile.apple) == nil
                precondition(accepted == (sample != nil && count > 0))
                guard accepted, let sample else { continue }
                let units = PlankHardwareVideoDecoder.scan(UnsafeBufferPointer(start: sample, count: count),
                                                           h264: profile == .h264)
                precondition(units?.parameters.count == (profile == .h264 ? 2 : 3))
                precondition((units?.byteCount ?? 0) > 0)
                precondition(bookmark.videoProblem(mac: !profile.apple) != nil)
                bookmark.profileTargets = [profile.rawValue: 65_000]
                bookmark.videoBitrateKbps = 65_000
                store.add(bookmark)
                bookmark.spatialDisplaySize = .ultrawide
                if !profile.apple {
                    precondition((bookmark.videoProblem(mac: false) != nil) == (profile == .h264))
                    var reply = ["PlankCaptureSource": capture.rawValue,
                                 "PlankEncodingMode": profile.rawValue, "PlankEncoderBackend": "nvenc-direct"]
                    precondition(video.matchesLinuxReply(reply))
                    reply["PlankCaptureSource"] = "other"
                    precondition(!video.matchesLinuxReply(reply))
                    let topology = PlankTopology(schemaVersion: 13, featureFlags: 0, generation: "test",
                        desktopWidth: 1920, desktopHeight: 1080, layout: .init(kind: "single", virtualModes: []))
                    let request = PlankStreamRequest.negotiation(topology: topology, frameRate: 60,
                                                               encoderTargetKbps: 65_000, profile: profile)
                    let settings = request["video"] as! [String: Any]
                    precondition(settings["negotiated_format"] as? Int == profile.format)
                    precondition(settings["codec"] as? Int == (profile == .h264 ? 0 : 1))
                    precondition(settings["ten_bit"] as? Bool == (profile == .nvenc10))
                } else {
                    bookmark.streamFrameRate = 90
                    precondition(bookmark.videoProblem(mac: true) != nil)
                    bookmark.streamFrameRate = 60
                    bookmark.secondDisplaySize = .portrait1280
                    precondition(bookmark.videoProblem(mac: true) != nil)
                }
            }
        }
        let reloaded = HostStore(defaults: defaults)
        precondition(reloaded.hosts.count == 7 && reloaded.hosts == store.hosts)
        print("Vision bookmark profiles: six capture/profile pairs, shared test frames, Host and layout checks passed.")
    }

    static func macContract(token: String, challenge: String, encoding: PlankVideoProfile) throws {
        let profile: [String: Any] = ["capture_source": "screencapturekit", "encoder_backend": "videotoolbox",
            "encoding_mode": encoding.rawValue, "codec": "hevc", "profile": encoding == .apple420 ? "main10" : "rext",
            "bit_depth": 10, "chroma": encoding == .apple420 ? "4:2:0" : "4:4:4", "matrix": "bt709", "range": "full",
            "rgb_identity": false, "primaries": "bt709", "transfer": "srgb"]
        let capture: [String: Any] = ["id": "test", "width": 5120, "height": 2160,
            "logical_bounds": ["x": 0, "y": 0, "width": 5120, "height": 2160], "encoding_profile": profile]
        let values: [String: Any] = ["schema_version": 13, "feature_flags": 7897201,
            "generation": UUID().uuidString.lowercased(), "capture": capture]
        func decode(_ object: [String: Any]) throws -> PlankMacHost {
            let wire = try JSONSerialization.data(withJSONObject: object)
            let decoded = try JSONSerialization.jsonObject(with: wire) as! [String: Any]
            return try PlankMacHost(decoded, width: 5120, height: 2160, bitrate: 50000, mtu: 1344, encoding: encoding)
        }
        let mac = try decode(values)
        precondition(mac.topology.outputs.count == 1 && mac.topology.desktopWidth == 5120)
        let changed = profile.merging(["matrix": "identity"]) { _, new in new }
        var invalid = values
        invalid["capture"] = capture.merging(["encoding_profile": changed]) { _, new in new }
        expectFailure { _ = try decode(invalid) }
        var agreement = PlankMacHost.offer(encoding)
        let offers = agreement["features"] as! [String: [[String: Any]]]
        agreement["features"] = offers.mapValues { $0[0] }
        agreement["launch_schema"] = 7
        try PlankMacHost.validate(agreement, encoding: encoding)
        expectFailure { try PlankMacHost.validate(agreement, encoding: encoding == .apple444 ? .apple420 : .apple444) }
        agreement["required_features"] = ["desktop", "input", "camera"]
        expectFailure { try PlankMacHost.validate(agreement, encoding: encoding) }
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
