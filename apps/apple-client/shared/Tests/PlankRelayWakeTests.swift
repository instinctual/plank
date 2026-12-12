import Foundation

@MainActor
enum PlankRelayWakeTests {
    static func run() async throws {
        let suite = "plank.vision.wake-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var removed: [UUID] = []
        let store = HostStore(defaults: defaults) { removed.append($0) }
        let monitor = PlankBookmarkMonitor()
        let port = UInt16(CommandLine.arguments[1])!
        let wake = PlankRelayWake(port: port)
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
        precondition(!store.remove(host, protecting: nil), "a stale confirmation cannot remove a changed bookmark")
        precondition(!store.remove(changed, protecting: changed.id), "protect the live session")
        let duplicate = HostBookmark(name: "Other", address: changed.address, port: changed.port)
        store.add(duplicate)
        precondition(store.remove(changed, protecting: duplicate.id))
        precondition(!store.remove(changed, protecting: nil))
        precondition(removed == [changed.id])
        let restored = HostStore(defaults: defaults).hosts
        precondition(!restored.contains { $0.id == host.id } && restored.contains { $0.id == duplicate.id })
        wake.request(host, store: store, monitor: monitor, defaults: defaults)
        precondition(wake.pendingID == nil)

        // The fixture only listens on an ephemeral loopback port.
        var local = HostBookmark(name: "Test", address: "127.0.0.1")
        store.add(local)
        await monitor.refresh([local]) { _ in .offline }
        let request = wake.request(local, store: store, monitor: monitor, defaults: defaults)
        precondition(wake.pendingID == local.id && wake.feedback?.state == .sending)
        precondition(wake.feedback?.autoDismissAfter == nil)
        wake.dismiss(wake.feedback!.id)
        precondition(wake.pendingID == local.id, "dismissing feedback cannot cancel a pending request")
        precondition(wake.request(local, store: store, monitor: monitor, defaults: defaults) == nil)
        await request?.value
        precondition(wake.pendingID == nil && wake.feedback?.state == .accepted)
        let accepted = wake.feedback!
        precondition(accepted.autoDismissAfter == .seconds(5))
        precondition(monitor[local] == .offline, "a relay acknowledgement is not a workstation response")
        precondition(wake.feedback?.message(status: monitor[local]).contains("Wake request accepted") == true)
        await monitor.refresh([local]) { _ in .init(fields: ["PlankAuth": "1"]) }
        precondition(wake.feedback?.message(status: monitor[local]) == "Test is online.")
        local.name = "Renamed"
        store.update(local)
        wake.bookmarksChanged(store.hosts)
        precondition(wake.feedback?.message(status: monitor[local]) == "Renamed is online.")
        precondition(wake.feedback?.id == accepted.id, "status and name changes must not restart the timer")
        wake.dismiss(accepted.id)
        precondition(wake.feedback == nil && monitor[local].state == .online)
        await monitor.refresh([local]) { _ in .offline }
        let missing = PlankRelayWake.Failure(message: "wake MAC is not configured for this forwarding row")
        await wake.request(local, store: store, monitor: monitor, defaults: defaults)?.value
        wake.dismiss(accepted.id)
        precondition(wake.feedback?.autoDismissAfter == nil, "failures remain visible")
        precondition(wake.feedback?.state == .failed(missing.message))
        precondition(wake.feedback?.message(status: monitor[local]).contains(missing.message) == true)
        wake.dismiss(wake.feedback!.id)
        precondition(wake.pendingID == nil && wake.feedback == nil)

        // Simulate deleting a target before the request task has run.
        let pending = wake.request(local, store: store, monitor: monitor, defaults: defaults)
        precondition(store.remove(local, protecting: nil))
        wake.bookmarksChanged(store.hosts)
        await pending?.value
        precondition(wake.feedback == nil)
        for expected: PlankRelayWake.Failure in [.invalid, .invalid, .invalid, .timeout] {
            do {
                let timeout: Duration = expected == .timeout ? .milliseconds(500) : .seconds(3)
                try await PlankRelayWake.send(to: "127.0.0.1", port: port, timeout: timeout)
                preconditionFailure("Unexpected successful wake response")
            } catch let failure as PlankRelayWake.Failure {
                precondition(expected == failure)
            }
        }
        print("Native bookmark removal, Wake PC feedback, empty request, relay errors and timeout passed.")
    }
}
