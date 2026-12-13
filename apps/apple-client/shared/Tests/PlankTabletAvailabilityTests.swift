// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

@main
struct PlankTabletAvailabilityTests {
    typealias Status = PlankTabletAvailability

    @MainActor
    static func main() async throws {
        let paired = ["id": "chosen", "paired": true, "connected": false] as [String: Any]
        let awake = ["id": "chosen", "paired": true, "connected": true] as [String: Any]
        let other = ["id": "other", "paired": true, "connected": true] as [String: Any]
        func response(_ changes: [String: Any] = [:]) throws -> Data {
            let base: [String: Any] = [
                "id": 1, "version": 1, "ok": true, "relayKey": String(repeating: "ab", count: 32),
                "selected": "chosen", "tablets": [paired, other], "attached": false,
                "initialSetup": false, "captureActive": false, "captureBusy": false, "usbTablets": []
            ]
            return try JSONSerialization.data(withJSONObject: base.merging(changes) { _, new in new })
        }
        func expect(_ result: Status, _ changes: [String: Any]) throws {
            let state = try Status.decode(response(changes))
            precondition(state == result)
        }
        try expect(.sleeping, [:])
        try expect(.sleeping, ["attached": true]) // Another device cannot satisfy the selection.
        try expect(.noTablet, ["tablets": [other]])
        try expect(.waking, ["tablets": [awake]])
        try expect(.available, ["tablets": [awake], "attached": true])
        try expect(.available, ["usbTablets": [["active": true]], "attached": true])
        try expect(.busy, ["tablets": [awake], "attached": true, "captureBusy": true])
        try expect(.unknown, ["bluetoothAvailable": false, "tablets": [], "selected": "",
                              "initialSetup": true, "tcpPort": 28991])
        for bad: [String: Any] in [["ok": false], ["id": 2], ["version": 2], ["relayKey": "short"]] {
            let value = try response(bad)
            precondition((try? Status.decode(value)) == nil)
        }
        let payload = try response()
        let prefix = Data([UInt8(truncatingIfNeeded: payload.count), UInt8(payload.count >> 8)])
        var record = Status.Record()
        for byte in (prefix + payload).dropLast() {
            let result = try record.append(Data([byte]))
            precondition(result == nil)
        }
        let complete = try record.append(payload.suffix(1))
        precondition(complete == .sleeping)
        for invalid in [Data(), Data([1, 0]), Data([1, 16]), prefix + payload + Data([1])] {
            var malformed = Status.Record()
            do { _ = try malformed.append(invalid); preconditionFailure("Accepted invalid record") }
            catch is Status.InvalidStatus {}
        }

        var selection: Int? = nil
        var observed: [Status] = []
        await Status.wait(selected: { selection }, check: { _ in fatalError("Off must not probe") },
                          report: { observed.append($0) })
        precondition(observed.isEmpty)
        selection = 1
        var responses: [Status] = [.unreachable, .busy, .sleeping, .waking, .available]
        await Status.wait(selected: { selection }, check: { id in
            if id == 1 { selection = 2; return .available } // obsolete successful reply
            return responses.removeFirst()
        }, report: { observed.append($0) }, interval: .zero)
        precondition(observed == [.checking, .checking, .unreachable, .busy, .sleeping, .waking])
        precondition(responses.isEmpty)
        let cancelled = Task { @MainActor in
            await Status.wait(selected: { 1 }, check: { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return .sleeping
            }, report: { precondition($0 == .checking) }, interval: .zero)
        }
        await cancelled.value
        print("Tablet status, selection, wake and cancellation passed")
    }
}
