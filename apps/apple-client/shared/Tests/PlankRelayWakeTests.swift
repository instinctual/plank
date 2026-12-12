import Foundation

@MainActor
enum PlankRelayWakeTests {
    static func run() async throws {
        let suite = "plank.vision.wake-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = HostStore(defaults: defaults)
        let monitor = PlankBookmarkMonitor()
        let wake = PlankRelayWake()
        let host = HostBookmark(name: "Saved", address: "studio.example", port: 30200)
        store.add(host)
        await monitor.refresh([host]) { _ in .offline }
        precondition(!defaults.bool(forKey: PlankRelayWake.enabledKey))
        wake.request(host, store: store, monitor: monitor, defaults: defaults)
        precondition(wake.pendingID == nil)
        defaults.set(true, forKey: PlankRelayWake.enabledKey)

        precondition(PlankRelayWake.target(host, status: .offline, enabled: true) == host.address)
        precondition(PlankRelayWake.target(host, status: .offline, enabled: false) == nil)
        for status: PlankBookmarkStatus in [.checking, .identityChanged, .certificateError, .init(fields: ["PlankAuth": "1"]),
                                            .init(fields: ["PlankAuth": "1", "PlankOccupied": "1"])] {
            precondition(PlankRelayWake.target(host, status: status, enabled: true) == nil)
        }
        for address in ["", "bad host", "https://studio.example", "host:123", "[broken]", "a@b", "a\nb"] {
            var invalid = host
            invalid.address = address
            precondition(PlankRelayWake.target(invalid, status: .offline, enabled: true) == nil)
        }
        let bracketed = HostBookmark(name: "IPv6", address: "[2001:db8::1]")
        precondition(PlankRelayWake.target(bracketed, status: .offline, enabled: true) == "2001:db8::1")
        let nearby = HostBookmark(name: "Nearby", address: "nearby.example")
        let id = store.add(discoveredHost: nearby)
        var saved = HostStore(defaults: defaults).hosts.first { $0.id == id }!
        precondition(PlankRelayWake.target(saved, status: .offline, enabled: true) == nil)
        saved.name = "Renamed"
        store.update(saved)
        precondition(store.hosts.first { $0.id == id }!.isDiscovered)
        saved.address = "manual.example"
        store.update(saved)
        precondition(!store.hosts.first { $0.id == id }!.isDiscovered)
        // An old menu cannot wake a deleted or retargeted bookmark.
        var changed = host
        changed.address = "new.example"
        store.update(changed)
        wake.request(host, store: store, monitor: monitor, defaults: defaults)
        precondition(wake.pendingID == nil)
        store.remove(changed)
        wake.request(host, store: store, monitor: monitor, defaults: defaults)
        precondition(wake.pendingID == nil)

        // The fixture only listens on an ephemeral loopback port.
        let port = UInt16(CommandLine.arguments[1])!
        let missing = PlankRelayWake.Failure(message: "wake MAC is not configured for this forwarding row")
        for expected: PlankRelayWake.Failure? in [nil, missing, .invalid, .invalid, .invalid, .timeout] {
            do {
                let timeout: Duration = expected == .timeout ? .milliseconds(500) : .seconds(3)
                try await PlankRelayWake.send(to: "127.0.0.1", port: port, timeout: timeout)
                precondition(expected == nil)
            } catch let failure as PlankRelayWake.Failure {
                precondition(expected == failure)
            }
        }
        print("Native Wake PC opt-in, saved offline targets, empty request, replies and timeout passed.")
    }
}
