import Combine
import Foundation
import Network

@MainActor
final class HostDiscovery: ObservableObject {
    @Published private(set) var hosts: [DiscoveredHost] = []
    @Published private(set) var isSearching = false

    @Published private(set) var resolving: DiscoveredHost?
    @Published private(set) var resolutionError: String?
    private var browser: NWBrowser?
    private var generation = UUID()

    func start() {
        guard browser == nil else { return }
        resolutionError = nil
        let generation = UUID()
        self.generation = generation

        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(
            for: .bonjour(type: "_nvstream._tcp", domain: nil),
            using: parameters
        )

        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.generation == generation, self.browser != nil else { return }
                switch state {
                case .ready:
                    self.isSearching = true
                case .failed, .cancelled:
                    self.stop()
                    self.resolutionError = "Nearby discovery stopped. Try again or add a bookmark manually."
                default:
                    break
                }
            }
        }

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { result -> DiscoveredHost? in
                guard case let .service(name, type, domain, interface) = result.endpoint else { return nil }
                return DiscoveredHost(
                    serviceName: name, type: type, domain: domain,
                    interfaceIndex: UInt32(interface?.index ?? 0)
                )
            }
            .sorted { $0.serviceName.localizedStandardCompare($1.serviceName) == .orderedAscending }

            Task { @MainActor in
                guard let self, self.generation == generation, self.browser != nil else { return }
                self.hosts = found
            }
        }

        self.browser = browser
        browser.start(queue: .global(qos: .userInitiated))
    }

    func resolve(_ service: DiscoveredHost) async -> HostBookmark? {
        guard resolving == nil, hosts.contains(service) else { return nil }
        resolving = service
        resolutionError = nil
        let attempt = generation
        let result = await Task.detached(priority: .userInitiated) { () -> HostBookmark? in
            var address = [CChar](repeating: 0, count: 1024)
            var port: UInt16 = 0
            guard plank_vision_resolve_service(service.serviceName, service.type, service.domain,
                    service.interfaceIndex, &address, address.count, &port, 3000) == 0,
                  let host = address.withUnsafeBufferPointer({ String(validatingCString: $0.baseAddress!) })
            else { return nil }
            return HostBookmark(name: service.serviceName, address: host, port: port)
        }.value
        guard generation == attempt else { return nil }
        resolving = nil
        guard !Task.isCancelled, hosts.contains(service) else { return nil }
        if result == nil { resolutionError = "Could not resolve this workstation. Try again." }
        return result
    }

    func stop() {
        resolving = nil
        resolutionError = nil
        generation = UUID()
        browser?.cancel()
        browser = nil
        isSearching = false
        hosts = []
    }
}
