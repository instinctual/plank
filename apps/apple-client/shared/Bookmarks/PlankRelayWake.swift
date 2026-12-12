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
    struct Feedback: Equatable {
        enum State: Equatable { case sending, accepted, failed(String) }
        let id = UUID()
        var host: HostBookmark
        let state: State

        var autoDismissAfter: Duration? { state == .accepted ? .seconds(5) : nil }

        // A relay acknowledgement confirms delivery of the request. Only the
        // independent workstation probe can say the desktop is reachable.
        func message(status: PlankBookmarkStatus) -> String {
            switch state {
            case .sending:
                return "Sending a wake request for \(host.name)…"
            case .accepted:
                switch status.state {
                case .online: return "\(host.name) is online."
                case .inSession: return "\(host.name) is online and in a session."
                case .identityChanged, .certificateError:
                    return "Wake request accepted for \(host.name). Check the workstation identity before connecting."
                case .checking, .offline:
                    return "Wake request accepted for \(host.name). Waiting for it to come online."
                }
            case .failed(let reason):
                return "Couldn’t wake \(host.name). \(reason)"
            }
        }
    }

    @Published private(set) var feedback: Feedback?
    var pendingID: UUID? { feedback?.state == .sending ? feedback?.host.id : nil }
    private var task: Task<Void, Never>?
    private let port: UInt16

    init(port: UInt16 = 28988) { self.port = port }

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

    @discardableResult
    func request(_ selected: HostBookmark, store: HostStore, monitor: PlankBookmarkMonitor,
                 defaults: UserDefaults = .standard) -> Task<Void, Never>? {
        // A row menu can outlive a status change, bookmark edit or preference change.
        guard pendingID == nil,
              let host = store.hosts.first(where: { selected.sameDestination(as: $0) }),
              let address = Self.target(host, status: monitor[host], enabled: defaults.bool(forKey: Self.enabledKey))
        else { return nil }
        feedback = Feedback(host: host, state: .sending)
        task = Task { [weak self, port] in
            guard !Task.isCancelled else { return }
            let result: Feedback.State
            do {
                try await Self.send(to: address, port: port)
                result = .accepted
            } catch {
                result = .failed((error as? Failure)?.message ?? "Couldn’t reach the PLANK Relay wake service.")
            }
            guard !Task.isCancelled, let self else { return }
            task = nil
            guard let current = store.hosts.first(where: { host.sameDestination(as: $0) }) else {
                feedback = nil
                return
            }
            feedback = Feedback(host: current, state: result)
        }
        return task
    }

    func bookmarksChanged(_ hosts: [HostBookmark]) {
        guard let feedback else { return }
        guard let current = hosts.first(where: { feedback.host.sameDestination(as: $0) }) else {
            cancel()
            return
        }
        if current.name != feedback.host.name {
            self.feedback?.host = current
        }
    }

    // A previous banner can finish fading while a new request is in flight.
    func dismiss(_ id: UUID) {
        guard feedback?.id == id, pendingID == nil else { return }
        feedback = nil
    }

    func cancel() {
        task?.cancel()
        task = nil
        feedback = nil
    }

    struct Failure: Error, Equatable {
        let message: String
        static let invalid = Self(message: "The PLANK Relay wake service sent an invalid reply.")
        static let timeout = Self(message: "The PLANK Relay wake service didn’t respond in time.")
    }

    nonisolated static func send(to address: String, port: UInt16,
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
