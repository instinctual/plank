// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

@main
struct PlankTabletAvailabilityTests {
    typealias Status = PlankTabletAvailability

    @MainActor
    static func main() async throws {
        try directUSB()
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

    static func directUSB() throws {
        precondition(PlankDirectUSB.peer(address: 0x0a141f02, mask: 0xfffffffc) == "10.20.31.1")
        precondition(PlankDirectUSB.peer(address: 0x0a141f02, mask: 0xffffff00) == nil)
        precondition(PlankDirectUSB.peer(address: 0x0a141f01, mask: 0xfffffffc) == nil)
        let id = Data(repeating: 0x11, count: 16)
        let client = Data(repeating: 0x22, count: 32)
        let relay = Data(repeating: 0x33, count: 32)
        var record = PlankDirectUSB(requestID: id)
        let request = try record.request(publicKey: client)
        precondition(request == Data("PLTRTCP1".utf8) + Data([4, 1]) + id + client)
        let reply = Data([1]) + id + relay + Data([10,20,31,1,62,113])
        for byte in reply.dropLast() {
            let result = try record.append(Data([byte]), peer: "10.20.31.1")
            precondition(result == nil)
        }
        let result = try record.append(reply.suffix(1), peer: "10.20.31.1")
        precondition(result?.0 == relay && result?.1 == 28990)
        for index in [0, 3, 52, 53, 55] {
            var invalid = reply
            if index == 55 { invalid.append(1) }
            else if index == 53 { invalid[53] = 0; invalid[54] = 0 }
            else { invalid[index] ^= 1 }
            var test = PlankDirectUSB(requestID: id)
            do { _ = try test.append(invalid, peer: "10.20.31.1"); preconditionFailure("Invalid USB reply") }
            catch is Status.InvalidStatus {}
        }
    }
}
