// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The two development apps can coexist with the TestFlight pair. A build
/// only ever sends and accepts links in its own namespace.
public enum DrawingAppLinks {
#if PLANK_DEVELOPMENT_PAIR
    public static let vision = "plank-vision-dev"
    public static let setup = "plank-relay-setup-dev"
    static let registrationService = "la.instinctual.PLANK.Dev.DrawingRegistration"
#else
    public static let vision = "plank-vision"
    public static let setup = "plank-relay-setup"
    static let registrationService = "la.instinctual.PLANK.DrawingRegistration"
#endif
}

// Shared limits and scalar validation. Status envelopes and app links keep
// their distinct field sets, rejection ordering and authority checks.
enum PlankDrawingHandoffContract {
    static let revision = "plank-drawing-handoff-v1+r3"
    static let scheme = DrawingAppLinks.vision
    static let host = "handoff"
    static let path = "/v1"
    static let parameter = "d"
    static let maxURLBytes = "\(scheme)://handoff/v1?d=".utf8.count + maxEncodedCharacters
    static let maxEncodedCharacters = 5462
    static let maxDecodedBytes = 4096
    static let minDecodedBytes = 2
    static let version = 1
    static let protocolName = "pltr-raw-hid"
    static let protocolVersion = 1
    static let protocolRawHID = 1
    static let protocolLinkTypeTCP = 2
    static let minRoutes = 1
    static let maxRoutes = 8
    static let identityHexLength = 64
    static let maxDisplayNameBytes = 64
    static let maxRouteAddressBytes = 64
    static let maxInterfaceBytes = 15
    /// Contract §10.5: bounded, process-lifetime, non-persistent.
    static let recentRequestIDCapacity = 16

    static func isCanonicalIdentity(_ text: String) -> Bool {
        guard text.utf8.count == PlankDrawingHandoffContract.identityHexLength else {
            return false
        }
        return text.utf8.allSatisfy {
            ($0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9")) ||
                ($0 >= UInt8(ascii: "a") && $0 <= UInt8(ascii: "f"))
        }
    }

    static func isCanonicalRequestID(_ text: String) -> Bool {
        let bytes = [UInt8](text.utf8)
        guard bytes.count == 36 else { return false }
        let hyphens = [8, 13, 18, 23]
        for (offset, byte) in bytes.enumerated() {
            if hyphens.contains(offset) {
                guard byte == UInt8(ascii: "-") else { return false }
                continue
            }
            let isDigit = byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
            let isLowerHex = byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "f")
            guard isDigit || isLowerHex else { return false }
        }
        return true
    }

    static func isAcceptableDisplayName(_ text: String) -> Bool {
        let byteCount = text.utf8.count
        guard byteCount >= 1, byteCount <= PlankDrawingHandoffContract.maxDisplayNameBytes else {
            return false
        }
        for scalar in text.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F { return false }
        }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func isAcceptableInterface(_ text: String) -> Bool {
        let bytes = [UInt8](text.utf8)
        guard bytes.count >= 1,
              bytes.count <= PlankDrawingHandoffContract.maxInterfaceBytes else { return false }
        return bytes.allSatisfy { byte in
            (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z")) ||
                (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z")) ||
                (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")) ||
                byte == UInt8(ascii: ".") || byte == UInt8(ascii: "_") ||
                byte == UInt8(ascii: "-")
        }
    }
}
