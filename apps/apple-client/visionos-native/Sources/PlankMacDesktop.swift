import Foundation

/// Mac Hosts finish negotiation over pinned HTTPS before the media connection.
/// Only the three required features are requested. No implicit profile changes.
struct PlankMacDesktop {
    static let flags = 7897201
    let encoding: PlankVideoProfile
    static let transport = "plank-native/2"
    static let required = ["desktop", "audio", "input"]
    let width: Int
    let height: Int
    let bitrate: Int
    let mtu: UInt32
    let generation: String
    let capture: [String: Any]
    let captureID: String

    private static func profiles(_ encoding: PlankVideoProfile) -> [String: [String: Any]] {
        ["desktop": ["schema_version": 1, "encoding_mode": encoding.rawValue],
         "audio": ["schema_version": 1, "codec": "opus", "sample_rate": 48000,
                   "channels": 2, "packet_duration_ms": 5],
         "input": ["schema_version": 1, "keyboard": true, "mouse": "absolute", "pen": "normalized"]]
    }

    static func offer(_ encoding: PlankVideoProfile) -> [String: Any] {
        ["schema_version": 1, "transport": transport, "required_features": required,
         "features": profiles(encoding).mapValues { [$0] }]
    }

    static func display(width: Int, height: Int, encoding: PlankVideoProfile) -> [String: Any] {
        ["schema_version": 3, "width": width, "height": height, "scale": 1, "encoding_mode": encoding.rawValue]
    }

    private static func matches(_ object: [String: Any], _ expected: [String: Any]) -> Bool {
        expected.allSatisfy { key, wanted in
            guard let value = object[key] as? NSObject else { return false }
            if let n = value as? NSNumber, let target = wanted as? NSNumber,
               CFGetTypeID(n) != CFGetTypeID(target) { return false }
            return value.isEqual(wanted)
        }
    }

    static func validate(_ response: [String: Any], encoding: PlankVideoProfile,
                         launch: PlankMacDesktop? = nil) throws {
        let error = PlankHTTPError.invalidResponse("The Mac Host did not confirm \(encoding.title), stereo audio and input.")
        guard encoding.apple else { throw error }
        var expected = profiles(encoding)
        let schema: Int
        if let launch {
            expected = launch.features
            schema = 7
        } else {
            guard matches(response, ["launch_schema": 7]) else { throw error }
            schema = 1
        }
        guard response.count <= 16, matches(response, ["schema_version": schema, "transport": transport]),
              let names = response["required_features"] as? [String], names.count == required.count,
              Set(names) == Set(required),
              let selected = response["features"] as? [String: Any], selected.count <= 32 else { throw error }
        for (name, profile) in expected {
            guard let actual = selected[name] as? [String: Any], actual.count <= 32,
                  matches(actual, profile) else { throw error }
        }
        for (name, profile) in selected where expected[name] == nil && !(profile is NSNull) { throw error }
    }

    init(_ data: [String: Any], width: Int, height: Int, bitrate: Int, mtu: UInt32,
         encoding: PlankVideoProfile) throws {
        guard encoding.apple, Self.matches(data, ["schema_version": 13, "feature_flags": Self.flags]),
              let generation = data["generation"] as? String,
              UUID(uuidString: generation)?.uuidString.lowercased() == generation,
              generation != "00000000-0000-0000-0000-000000000000",
              let capture = data["capture"] as? [String: Any],
              let id = capture["id"] as? String, !id.isEmpty, id.utf8.count <= 128,
              Self.matches(capture, ["width": width, "height": height]),
              let bounds = capture["logical_bounds"] as? [String: Any],
              Self.matches(bounds, ["width": width, "height": height]),
              let x = bounds["x"] as? Double, let y = bounds["y"] as? Double,
              abs(x) <= 65536, abs(y) <= 65536,
              let profile = capture["encoding_profile"] as? [String: Any],
              Self.matches(profile, ["capture_source": "screencapturekit", "encoder_backend": "videotoolbox",
                  "encoding_mode": encoding.rawValue, "codec": "hevc",
                  "profile": encoding == .apple420 ? "main10" : "rext", "bit_depth": 10,
                  "chroma": encoding.chroma, "matrix": "bt709", "range": "full", "rgb_identity": false,
                  "primaries": "bt709", "transfer": "srgb"]) else {
            throw PlankHTTPError.invalidResponse("The Mac Host did not confirm the requested display and color profile.")
        }
        self.encoding = encoding
        self.width = width
        self.height = height
        self.bitrate = bitrate
        self.mtu = mtu
        self.capture = capture
        self.captureID = id
        self.generation = generation
    }

    var topology: PlankTopology {
        let output = PlankTopology.Output(id: captureID, name: "Mac desktop", x: 0, y: 0,
            width: width, height: height, primary: true, sourceRect: .init(x: 0, y: 0, width: width, height: height))
        return PlankTopology(schemaVersion: 13, featureFlags: Self.flags, generation: generation,
            desktopWidth: width, desktopHeight: height, layout: .init(kind: "fixed", virtualModes: []),
            outputs: [output])
    }

    var features: [String: [String: Any]] {
        var profiles = Self.profiles(encoding)
        profiles["desktop"] = ["schema_version": 1, "encoding_mode": encoding.rawValue, "width": width,
                               "height": height, "frame_rate": 60, "bitrate_kbps": bitrate]
        return profiles
    }

    func launchRequest(challenge: String?) -> [String: Any] {
        var request: [String: Any] = ["schema_version": 7, "transport": Self.transport,
            "required_features": Self.required, "features": features, "capture_generation": generation,
            "capture_id": captureID, "max_udp_payload_size": mtu]
        if let challenge { request["sleep_resume_v1"] = challenge }
        return request
    }

    func token(from reply: [String: Any], port: UInt16) throws -> String {
        try Self.validate(reply, encoding: encoding, launch: self)
        guard Self.matches(reply, ["state": "connecting", "udp_port": port, "max_udp_payload_size": mtu]),
              let actual = reply["capture"] as? NSDictionary, actual.isEqual(to: capture),
              let token = reply["transport_token"] as? String, token.utf8.count == 44,
              let bytes = Data(base64Encoded: token), bytes.count == 32, bytes.base64EncodedString() == token else {
            throw PlankHTTPError.invalidResponse("The Mac Host changed its display or stream settings during launch.")
        }
        return token
    }
}
