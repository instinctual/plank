import Foundation

private actor Probe {
    private(set) var calls = 0
    private(set) var peak = 0
    private var active = 0

    func run(_ result: PlankBookmarkStatus) async -> PlankBookmarkStatus {
        calls += 1
        active += 1
        peak = max(active, peak)
        defer { active -= 1 }
        try? await Task.sleep(for: .milliseconds(10))
        return result
    }
}

@main
struct PlankBookmarkStatusTests {
    @MainActor static func main() async throws {
        let online = PlankBookmarkStatus(fields: ["PlankAuth": "1"])
        precondition(online.state == .online && online.version == nil)
        var fields = ["PlankAuth": "1", "PlankSessionUser": "example-user", "PlankHostVersion": "1.7.2"]
        precondition(PlankBookmarkStatus(fields: fields) == online)
        fields["PlankOccupied"] = "1"
        fields["PlankHostMetadataVersion"] = "1"
        let occupied = PlankBookmarkStatus(fields: fields)
        precondition(occupied.state == .inSession && occupied.user == "example-user" && occupied.version == "1.7.2")
        for invalid in ["", "user name", "name@example.org", "file/path", String(repeating: "a", count: 65)] {
            fields["PlankSessionUser"] = invalid
            let hidden = PlankBookmarkStatus(fields: fields)
            precondition(hidden.state == .inSession && hidden.user == nil)
        }
        fields["PlankSessionUser"] = nil
        precondition(PlankBookmarkStatus(fields: fields).state == .inSession)
        fields["PlankAuth"] = "0"
        precondition(PlankBookmarkStatus(fields: fields) == .offline)

        let monitor = PlankBookmarkMonitor()
        let first = HostBookmark(name: "Desk", address: "workstation.example")
        let second = HostBookmark(name: "Other profile", address: "Workstation.example.")
        let other = HostBookmark(name: "Other port", address: first.address, port: 29000)
        precondition(monitor[first] == .checking)
        let probe = Probe()
        await monitor.refresh([first, second, other]) { host in
            await probe.run(host.port == first.port ? occupied : online)
        }
        let calls = await probe.calls
        precondition(calls == 2 && monitor[first] == occupied && monitor[second] == occupied && monitor[other] == online)
        // A previously reachable Host gets one retry. Drop old session details
        // when both probes fail or the bookmark's address changes.
        await monitor.refresh([first]) { _ in await probe.run(.offline) }
        let afterRetry = await probe.calls
        precondition(afterRetry == 4 && monitor[first] == .offline && monitor[other] == .checking)
        var edited = first
        edited.address = "new.example"
        await monitor.refresh([edited]) { _ in .identityChanged }
        precondition(monitor[first] == .checking && monitor[edited] == .identityChanged)

        let many = (0..<12).map { HostBookmark(name: "Desk", address: "desk\($0).example") }
        let load = Probe()
        await monitor.refresh(many) { _ in await load.run(online) }
        let peak = await load.peak
        precondition(peak <= 4 && many.allSatisfy { monitor[$0] == online })
        let started = AsyncStream<Void>.makeStream()
        let old = Task {
            await monitor.watch([first]) { _ in
                started.continuation.yield(())
                try? await Task.sleep(for: .seconds(5))
                return occupied
            }
        }
        for await _ in started.stream { break }
        old.cancel()
        monitor.clear()
        await old.value
        precondition(monitor[first] == .checking)
        print("Vision bookmark metadata, duplicate endpoints, retry, concurrency and cancellation passed.")
        try await PlankRelayWakeTests.run()
    }
}
