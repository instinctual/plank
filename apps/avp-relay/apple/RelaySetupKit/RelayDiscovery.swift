// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import CoreBluetooth

/// Core Bluetooth reports the user's decision. Start it first so the two
/// system dialogs are requested in sequence, without an extra app button.
public enum RelayBluetoothAccess: Equatable, Sendable {
    case ask, allowed, denied, restricted

    init(_ authorization: CBManagerAuthorization) {
        switch authorization {
        case .notDetermined: self = .ask
        case .allowedAlways: self = .allowed
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .restricted
        }
    }

    var startsBluetooth: Bool { self == .allowed || self == .ask }

    func startsNetwork(bluetoothScanning: Bool) -> Bool {
        // A powered-off or unsupported radio must not block Bonjour.
        self != .ask || !bluetoothScanning
    }
}

public struct BluetoothRelay: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let name: String
    public let signal: Int
}

/// Presence comes only from this scan's advertisements, never saved pairing.
struct RelayDiscovery {
    private(set) var relays: [BluetoothRelay] = []
    private var lastSeen: [UUID: TimeInterval] = [:]
    static let lifetime: TimeInterval = 5

    mutating func observe(id: UUID, advertisedName: String?, signal: Int,
                          connectable: Bool, now: TimeInterval) {
        expire(now: now)
        guard connectable else { remove(id); return }
        let index = relays.firstIndex { $0.id == id }
        guard index != nil || relays.count < 32 else { return }
        let advertisedName = advertisedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        // The service advertisement can arrive before its name. Wait for a
        // name from this scan rather than briefly displaying a generic row.
        let name = advertisedName.flatMap { $0.isEmpty ? nil : String($0.prefix(64)) }
            ?? index.map { relays[$0].name }
        guard let name else { return }
        let relay = BluetoothRelay(id: id, name: name, signal: signal)
        if let index { relays[index] = relay } else { relays.append(relay) }
        lastSeen[id] = now
    }

    mutating func expire(now: TimeInterval) {
        let expired = lastSeen.filter { now - $0.value >= Self.lifetime }.map(\.key)
        for id in expired { remove(id) }
    }

    private mutating func remove(_ id: UUID) {
        lastSeen.removeValue(forKey: id)
        relays.removeAll { $0.id == id }
    }
}

/// One visit per discovered service per round. Changed endpoints retire the
/// previous ticket immediately, even if its canceled socket is still closing.
struct RelayProbeQueue<Address: Equatable> {
    struct Ticket {
        let id: String
        let address: Address
        let token = UUID()
    }

    private(set) var candidates: [String: Address] = [:]
    private var pending: [String] = []
    private var running: [String: UUID] = [:]

    mutating func update(_ found: [String: Address]) -> [String] {
        let retired = candidates.keys.filter { candidates[$0] != found[$0] }
        for id in retired { running.removeValue(forKey: id) }
        pending.removeAll { candidates[$0] != found[$0] }
        pending += found.keys.filter { found[$0] != candidates[$0] }.sorted()
        candidates = found
        return retired
    }

    mutating func refresh() {
        let scheduled = Set(pending).union(running.keys)
        pending += candidates.keys.filter { !scheduled.contains($0) }.sorted()
    }

    mutating func next() -> Ticket? {
        guard running.count < 4, let id = pending.first, let address = candidates[id] else { return nil }
        pending.removeFirst()
        let ticket = Ticket(id: id, address: address)
        running[id] = ticket.token
        return ticket
    }

    mutating func finish(_ ticket: Ticket) -> Bool {
        guard running[ticket.id] == ticket.token else { return false }
        running.removeValue(forKey: ticket.id)
        return true
    }
}
