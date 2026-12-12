import CryptoKit
import Foundation

/// Stored independently of bookmark edits. The app owns one connection, and
/// only a completed, explicit server-info probe can enroll a workstation.
struct PlankHostTrust {
    struct Change: Error, Identifiable, Sendable {
        let id = UUID()
        let endpoint: String
        let previous: Data
        let proposed: Data

        var message: String {
            func fingerprint(_ data: Data) -> String {
                data.map { String(format: "%02X", $0) }.joined()
            }
            return "\(endpoint) presented a different Host key. Verify the new fingerprint with your administrator before signing in.\n\nSaved SHA-256\n\(fingerprint(previous))\n\nNew SHA-256\n\(fingerprint(proposed))"
        }
    }

    enum Failure: LocalizedError {
        case storage, stale
        var errorDescription: String? {
            switch self {
            case .storage: "PLANK could not read or save this workstation’s identity. Sign-in stopped."
            case .stale: "The workstation identity changed again. Connect again to verify it."
            }
        }
    }

    let directory: URL
    static let standard = Self(directory: URL.applicationSupportDirectory
        .appending(path: "PLANK/HostKeys", directoryHint: .isDirectory))

    // Apple exports RSA keys as PKCS#1. Wrap in SubjectPublicKeyInfo to match
    // the desktop Client's SHA-256 fingerprint. Only qualified RSA keys enter here.
    static func fingerprint(rsaPublicKey: Data) -> Data {
        func field(_ tag: UInt8, _ bytes: Data) -> Data {
            var count = bytes.count
            var length = [UInt8]()
            repeat {
                length.insert(UInt8(truncatingIfNeeded: count), at: 0)
                count >>= 8
            } while count != 0
            if bytes.count >= 128 { length.insert(0x80 | UInt8(length.count), at: 0) }
            return Data([tag] + length) + bytes
        }
        let rsa = Data([0x30,0x0d,0x06,0x09,0x2a,0x86,0x48,0x86,0xf7,0x0d,0x01,0x01,0x01,0x05,0x00])
        return Data(SHA256.hash(data: field(0x30, rsa + field(0x03, Data([0]) + rsaPublicKey))))
    }

    private func keyFile(for endpoint: String) -> URL {
        let name = SHA256.hash(data: Data(endpoint.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name)
    }

    private func savedKey(at file: URL) throws -> Data? {
        do {
            let key = try Data(contentsOf: file)
            guard key.count == 32 else { throw Failure.storage }
            return key
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw Failure.storage
        }
    }

    // A background check may read a saved key but cannot enroll or replace one.
    func matchesIfKnown(endpoint: String, key: Data) throws -> Bool {
        guard key.count == 32 else { throw Failure.storage }
        return try savedKey(at: keyFile(for: endpoint)).map { $0 == key } ?? true
    }

    // Authentication and automatic renewals may only use an existing pin.
    func requireKnown(endpoint: String, key: Data) throws {
        guard key.count == 32, try savedKey(at: keyFile(for: endpoint)) == key else {
            throw Failure.stale
        }
    }

    @MainActor
    func check(endpoint: String, key: Data, approval: Change? = nil) throws {
        guard key.count == 32 else { throw Failure.storage }
        let file = keyFile(for: endpoint)
        let saved = try savedKey(at: file)
        if let approval {
            guard approval.endpoint == endpoint, approval.previous == saved, approval.proposed == key
            else { throw Failure.stale }
        } else if let saved {
            guard saved != key else { return }
            throw Change(endpoint: endpoint, previous: saved, proposed: key)
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try key.write(to: file, options: .atomic)
        } catch {
            throw Failure.storage
        }
    }
}

/// The Host receives only the digest during launch. Neither the one-use
/// ticket nor its verifier is stored in bookmarks, Keychain or state restoration.
struct PlankWakeProof: Sendable {
    let verifier: String

    init() {
        verifier = SymmetricKey(size: .bits256).withUnsafeBytes {
            $0.map { String(format: "%02x", $0) }.joined()
        }
    }

    var challenge: String { Self.digest(verifier) }

    static func digest(_ verifier: String) -> String {
        SHA256.hash(data: Data(verifier.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func validToken(_ raw: String) -> Bool {
        if raw.utf8.count == 64 {
            return raw.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
        return raw.utf8.count == 44 && Data(base64Encoded: raw).map {
            $0.count == 32 && $0.base64EncodedString() == raw
        } == true
    }

    func grant(ticket: String?) -> PlankWakeGrant? {
        guard let ticket, Self.validToken(ticket) else { return nil }
        return PlankWakeGrant(ticket: ticket, verifier: verifier)
    }
}
