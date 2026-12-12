import Combine
import Foundation

@MainActor
final class HostStore: ObservableObject {
    @Published private(set) var hosts: [HostBookmark] = []

    @Published private(set) var loadWarning: String?
    private let defaults: UserDefaults
    private let storageKey = "plank.vision.hosts.v1"

    private let onRemove: (UUID) -> Void

    init(defaults: UserDefaults = .standard, onRemove: @escaping (UUID) -> Void = { _ in }) {
        self.defaults = defaults
        self.onRemove = onRemove
        load()
    }

    func add(name: String, address: String, port: UInt16,
             displaySize: SpatialDisplaySize = .standard,
             frameRate: Int = StreamFrameRate.defaultValue,
             videoBitrateKbps: Int = StreamBitrate.defaultKbps,
             secondDisplaySize: SpatialDisplaySize? = nil) {
        let host = HostBookmark(name: name, address: address, port: port,
                                spatialDisplaySize: displaySize,
                                streamFrameRate: frameRate,
                                videoBitrateKbps: videoBitrateKbps, secondDisplaySize: secondDisplaySize)
        add(host)
    }

    func add(_ host: HostBookmark) {
        hosts.append(host)
        sortAndSave()
    }

    func add(discoveredHost: HostBookmark) -> UUID {
        if let known = hosts.first(where: { $0.endpoint == discoveredHost.endpoint }) { return known.id }
        var saved = discoveredHost
        saved.isDiscovered = true
        hosts.append(saved)
        sortAndSave()
        return discoveredHost.id
    }

    func update(_ host: HostBookmark) {
        guard let index = hosts.firstIndex(where: { $0.id == host.id }) else { return }
        var edited = host
        edited.isDiscovered = hosts[index].isDiscovered && hosts[index].address == host.address
        hosts[index] = edited
        sortAndSave()
    }

    // A confirmation can outlive the original selection. Only delete the
    // saved row it named, even when multiple bookmarks point at one Host.
    @discardableResult
    func remove(_ host: HostBookmark, protecting activeID: UUID?) -> Bool {
        guard host.id != activeID,
              let index = hosts.firstIndex(where: { host.sameDestination(as: $0) }) else { return false }
        hosts.remove(at: index)
        save()
        onRemove(host.id)
        return true
    }

    func markConnected(_ host: HostBookmark) {
        guard let index = hosts.firstIndex(where: { $0.id == host.id }) else { return }
        hosts[index].lastConnectedAt = .now
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey) else { return }
        let items = (try? JSONSerialization.jsonObject(with: data)) as? [Any]
        let decoder = JSONDecoder()
        var seen = Set<UUID>()
        for item in items ?? [] {
            guard let bytes = try? JSONSerialization.data(withJSONObject: item, options: .fragmentsAllowed),
                  let host = try? decoder.decode(HostBookmark.self, from: bytes),
                  !host.address.isEmpty, host.port != 0, seen.insert(host.id).inserted else { continue }
            hosts.append(host)
        }
        if items == nil || hosts.count != items?.count {
            // Save the original bytes once before any later change can overwrite them.
            let backup = storageKey + ".recovery"
            if defaults.object(forKey: backup) == nil { defaults.set(data, forKey: backup) }
            loadWarning = "Some bookmarks could not be read. PLANK kept a copy of the original list."
        }
    }

    private func sortAndSave() {
        hosts.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(hosts) else { return }
        defaults.set(data, forKey: storageKey)
    }
}
