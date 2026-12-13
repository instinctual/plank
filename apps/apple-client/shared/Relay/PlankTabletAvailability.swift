// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Advisory only. A status reply cannot change the selected relay, approve
/// a device or open the input gate. The drawing link and Host still do that.
enum PlankTabletAvailability: Equatable, Sendable {
    case checking, unreachable, busy, noTablet, sleeping, waking, available, unknown

    var canProceed: Bool { self == .available || self == .unknown }

    // An idle relay has no drawing lease. Check physical HID presence and
    // the selected device, independent of the capture engine's activity.
    private struct Snapshot: Decodable {
        struct BluetoothTablet: Decodable {
            let id: String
            let paired, connected: Bool
        }
        struct USBTablet: Decodable { let active: Bool }
        let version, id: Int
        let ok, attached, initialSetup: Bool
        let captureBusy, bluetoothAvailable: Bool?
        let selected: String?
        let tablets: [BluetoothTablet]
        let usbTablets: [USBTablet]?
        let relayKey: String
        let tcpPort: UInt16?
    }

    static func decode(_ payload: Data) throws -> Self {
        guard (2...4096).contains(payload.count) else { throw InvalidStatus() }
        let status = try JSONDecoder().decode(Snapshot.self, from: payload)
        guard status.version == 1, status.id == 1, status.ok,
              status.tablets.count <= 16, (status.usbTablets?.count ?? 0) <= 8,
              PlankDrawingHandoffContract.isCanonicalIdentity(status.relayKey) else { throw InvalidStatus() }
        if status.captureBusy == true { return .busy }
        if status.usbTablets?.contains(where: { $0.active }) == true {
            return status.attached ? .available : .waking
        }
        if let selected = status.selected, !selected.isEmpty,
           let tablet = status.tablets.first(where: { $0.id == selected && $0.paired }) {
            guard tablet.connected else { return .sleeping }
            return status.attached ? .available : .waking
        }
        // The native Mac relay keeps its USB inventory private until
        // authentication. Let the normal authenticated attachment decide.
        if status.bluetoothAvailable == false && status.initialSetup &&
            status.tcpPort != nil && status.tablets.isEmpty { return .unknown }
        return status.attached && status.usbTablets == nil ? .available : .noTablet
    }

    struct InvalidStatus: Error {}

    // One status record, even when the link fragments its length prefix.
    struct Record {
        private var bytes = Data()
        mutating func append(_ chunk: Data) throws -> PlankTabletAvailability? {
            guard !chunk.isEmpty, chunk.count <= 4098 - bytes.count else { throw InvalidStatus() }
            bytes.append(chunk)
            guard bytes.count >= 2 else { return nil }
            let size = Int(bytes[0]) | Int(bytes[1]) << 8
            guard (2...4096).contains(size), bytes.count <= size + 2 else { throw InvalidStatus() }
            guard bytes.count == size + 2 else { return nil }
            return try decode(Data(bytes.dropFirst(2)))
        }
    }

    /// A change to the selected device invalidates even a successful result.
    /// One outstanding request per attempt, with no password or session held.
    @MainActor
    static func wait<Selection: Equatable>(
        selected: () -> Selection?, check: (Selection) async -> Self, report: (Self) -> Void,
        interval: Duration = .seconds(2)
    ) async {
        var previous: Selection?
        while !Task.isCancelled, let relay = selected() {
            if relay != previous { report(.checking) }
            previous = relay
            let result = await check(relay)
            guard !Task.isCancelled else { return }
            guard selected() == relay else { continue }
            if result.canProceed { return }
            report(result)
            do { try await Task.sleep(for: interval) } catch { return }
        }
    }
}
