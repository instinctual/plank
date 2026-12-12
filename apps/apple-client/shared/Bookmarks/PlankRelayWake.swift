import Combine
import Foundation
import Network

/// Wake is a user action, separate from bookmark polling and tablet pairing.
/// The desktop protocol is an empty TCP request. Connecting is the trigger.
@MainActor
final class PlankRelayWake: ObservableObject {
    // Keep the original key for existing Vision installations. Each native
    // app has its own preferences domain and starts with this switch off.
    static let enabledKey = "plank.vision.relayWakeEnabled"
    struct Notice: Identifiable {
        let id: UUID
        let title: String
        let message: String
    }

    @Published private(set) var pendingID: UUID?
    @Published var notice: Notice?
    private var task: Task<Void, Never>?

    static func target(_ host: HostBookmark, status: PlankBookmarkStatus, enabled: Bool) -> String? {
        guard enabled, !host.isDiscovered, status.state == .offline else { return nil }
        var address = host.address
        if address.hasPrefix("["), address.hasSuffix("]") {
            address = String(address.dropFirst().dropLast())
            guard IPv6Address(address) != nil else { return nil }
        }
        guard !address.isEmpty, host.port != 0,
              !address.utf8.contains(where: { $0 <= 32 || $0 == 127 }),
              address.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\?#@[]")) == nil,
              !address.contains(":") || IPv6Address(address) != nil else { return nil }
        return address
    }

    func request(_ selected: HostBookmark, store: HostStore, monitor: PlankBookmarkMonitor,
                 defaults: UserDefaults = .standard) {
        // A row menu can outlive a status change, bookmark edit or preference change.
        guard pendingID == nil,
              let host = store.hosts.first(where: { selected.sameDestination(as: $0) }),
              let address = Self.target(host, status: monitor[host], enabled: defaults.bool(forKey: Self.enabledKey))
        else { return }
        pendingID = host.id
        task = Task { [weak self] in
            let result: Notice
            do {
                try await Self.send(to: address)
                result = Notice(id: host.id, title: "Wake requested",
                                message: "The relay accepted the request for \(host.name). Connect when it comes online.")
            } catch {
                result = Notice(id: host.id, title: "Couldn’t wake \(host.name)",
                                message: (error as? Failure)?.message ?? "Couldn’t reach the PLANK Relay wake service.")
            }
            guard !Task.isCancelled, let self else { return }
            pendingID = nil
            task = nil
            notice = result
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        pendingID = nil
        notice = nil
    }

    struct Failure: Error, Equatable {
        let message: String
        static let invalid = Self(message: "The PLANK Relay wake service sent an invalid reply.")
        static let timeout = Self(message: "The PLANK Relay wake service didn’t respond in time.")
    }

    nonisolated static func send(to address: String, port: UInt16 = 28988,
                                 timeout: Duration = .seconds(5)) async throws {
        guard let port = NWEndpoint.Port(rawValue: port) else { throw Failure.invalid }
        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                try Task.checkCancellation()
                let connection = NetworkConnection(to: .hostPort(host: NWEndpoint.Host(address), port: port)) {
                    TCP()
                }
                var reply = Data()
                while reply.count < 512 {
                    let bytes = try await connection.receive(atLeast: 1, atMost: 512 - reply.count).content
                    guard !bytes.isEmpty else { throw Failure.invalid }
                    reply.append(bytes)
                    if let end = reply.firstIndex(of: 10) {
                        try validate(reply[..<end])
                        return
                    }
                }
                throw Failure.invalid
            }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw Failure.timeout
            }
            _ = try await group.next()
        }
    }

    nonisolated static func validate(_ data: Data) throws {
        guard let raw = String(data: data, encoding: .utf8) else { throw Failure.invalid }
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard line.rangeOfCharacter(from: .controlCharacters) == nil else { throw Failure.invalid }
        if line.hasPrefix("OK ") { return }
        if line.hasPrefix("ERROR ") { throw Failure(message: String(line.dropFirst(6))) }
        throw Failure.invalid
    }
}
