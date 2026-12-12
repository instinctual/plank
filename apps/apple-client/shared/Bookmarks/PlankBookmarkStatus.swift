import Combine
import Foundation

/// Public /serverinfo metadata for the browser only. Nothing here authorizes
/// a connection or becomes part of a saved bookmark.
struct PlankBookmarkStatus: Equatable, Sendable {
    enum State: String, Sendable {
        case checking = "Checking"
        case offline = "Offline"
        case online = "Online"
        case inSession = "In Session"
        case identityChanged = "Verify Identity"
        case certificateError = "Certificate Error"
    }

    let state: State
    let user: String?
    let version: String?

    static let checking = Self(.checking)
    static let offline = Self(.offline)
    static let identityChanged = Self(.identityChanged)
    static let certificateError = Self(.certificateError)

    private init(_ state: State, user: String? = nil, version: String? = nil) {
        self.state = state
        self.user = user
        self.version = version
    }

    init(fields: [String: String]) {
        guard fields["PlankAuth"] == "1" else { self.init(.offline); return }
        let occupied = fields["PlankOccupied"] == "1"
        let user = occupied ? fields["PlankSessionUser"].flatMap(Self.publicName) : nil
        let version = fields["PlankHostMetadataVersion"] == "1" ? fields["PlankHostVersion"] : nil
        self.init(occupied ? .inSession : .online, user: user, version: version.flatMap { value in
            (1...128).contains(value.utf8.count) && value.utf8.allSatisfy { (33...126).contains($0) } ? value : nil
        })
    }

    private static func publicName(_ name: String) -> String? {
        guard (1...64).contains(name.utf8.count), name.utf8.allSatisfy({ byte in
            switch byte {
            case 65...90, 97...122, 48...57, 45, 46, 95: true
            default: false
            }
        }) else { return nil }
        return name
    }
}

@MainActor
final class PlankBookmarkMonitor: ObservableObject {
    typealias Probe = @Sendable (HostBookmark) async -> PlankBookmarkStatus
    @Published private var results: [String: PlankBookmarkStatus] = [:]

    subscript(host: HostBookmark) -> PlankBookmarkStatus {
        results[host.endpoint] ?? .checking
    }

    func clear() { results.removeAll() }

    /// A visible browser owns this task. The view cancels it on an endpoint
    /// change, backgrounding or dismissal, including any pending URL requests.
    func watch(_ hosts: [HostBookmark], probe: @escaping Probe) async {
        while !Task.isCancelled && !hosts.isEmpty {
            await refresh(hosts, probe: probe)
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }

    func refresh(_ hosts: [HostBookmark], probe: @escaping Probe) async {
        guard !Task.isCancelled else { return }
        var seen = Set<String>()
        let unique = hosts.filter { seen.insert($0.endpoint).inserted }
        if !results.keys.allSatisfy(seen.contains) {
            results = results.filter { seen.contains($0.key) }
        }
        await withTaskGroup(of: (String, PlankBookmarkStatus).self) { group in
            var pending = unique.makeIterator()
            var active = 0
            while !Task.isCancelled {
                while active < 4, let host = pending.next() {
                    let state = self[host].state
                    let retry = state == .online || state == .inSession
                    group.addTask(priority: .utility) {
                        var status = await probe(host)
                        if retry && status == .offline && !Task.isCancelled {
                            status = await probe(host)
                        }
                        return (host.endpoint, status)
                    }
                    active += 1
                }
                guard let (endpoint, status) = await group.next(), !Task.isCancelled else { return }
                active -= 1
                if results[endpoint] != status { results[endpoint] = status }
            }
        }
    }
}
