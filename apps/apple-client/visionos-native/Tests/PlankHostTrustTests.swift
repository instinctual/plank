import Foundation

@main @MainActor
struct PlankHostTrustTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PlankHostTrust(directory: root)
        let first = PlankHostTrust.fingerprint(rsaPublicKey: Data(repeating: 1, count: 398))
        let other = PlankHostTrust.fingerprint(rsaPublicKey: Data(repeating: 2, count: 398))
        let host = HostBookmark(name: "First", address: "Host.Example.", port: 28989)
        var edited = host
        edited.name = "Renamed"
        edited.address = "host.example"
        precondition(host.sameDestination(as: edited))
        edited.port += 1
        precondition(!host.sameDestination(as: edited))
        let unknown = try store.matchesIfKnown(endpoint: host.endpoint, key: other)
        precondition(unknown && !FileManager.default.fileExists(atPath: root.path))
        try store.check(endpoint: host.endpoint, key: first)
        let reopened = PlankHostTrust(directory: root)
        let matches = try reopened.matchesIfKnown(endpoint: host.endpoint, key: first)
        let mismatch = try reopened.matchesIfKnown(endpoint: host.endpoint, key: other)
        precondition(matches && !mismatch)
        // A renewed certificate with the same public key needs no approval.
        try reopened.check(endpoint: host.endpoint, key: first)
        try reopened.check(endpoint: edited.endpoint, key: other)
        do {
            try reopened.check(endpoint: host.endpoint, key: other)
            fatalError("changed identity accepted")
        } catch let change as PlankHostTrust.Change {
            try reopened.check(endpoint: host.endpoint, key: first)
            do {
                try reopened.check(endpoint: host.endpoint, key: first, approval: change)
                fatalError("different key accepted under old approval")
            } catch PlankHostTrust.Failure.stale {}
            try reopened.check(endpoint: host.endpoint, key: other, approval: change)
            do {
                try reopened.check(endpoint: host.endpoint, key: other, approval: change)
                fatalError("stale approval reused")
            } catch PlankHostTrust.Failure.stale {}
        }
        try store.check(endpoint: host.endpoint, key: other)
        try FileManager.default.removeItem(at: root)
        try first.write(to: root)
        do {
            try store.check(endpoint: host.endpoint, key: first)
            fatalError("storage failure silently treated as a new Host")
        } catch PlankHostTrust.Failure.storage {}
        print("Vision Host identity, changed endpoint, key replacement and storage checks passed.")
    }
}
