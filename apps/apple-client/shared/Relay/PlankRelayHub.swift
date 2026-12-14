// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Network

/// One connection to the selected appliance. The codec, session routes and all
/// input transitions share this serial queue, including the old Host's releases.
private final class PlankRelayHub: @unchecked Sendable {
    static let shared = PlankRelayHub()
    let queue = DispatchQueue(label: "la.instinctual.plank.relay.input", qos: .userInteractive)
    private var sessions: [UUID: PlankRelaySessionBridge] = [:]
    private var owner: PlankRelaySessionBridge?
    private var link: PlankRelayLiveLink?
    var hasLink: Bool { queue.sync { link != nil } }
    private var lookup: Task<Void, Never>?
    private var epoch = UUID()
    private var retries = 0

    func update(_ session: PlankRelaySessionBridge, force: Bool = false,
                closeReason: PlankRelayCloseReason = .sessionEnded) {
        dispatchPrecondition(condition: .onQueue(queue))
        let eligible = !session.ended && session.devices != 0 && session.started
        if eligible { sessions[session.id] = session }
        else { sessions.removeValue(forKey: session.id) }
        if session.focused && eligible {
            if owner !== session || force {
                owner?.focused = false
                owner = session
                session.focused = true
                link?.select(session)
            }
            if link == nil && lookup == nil { connect() }
        } else if owner === session {
            owner = nil
            link?.select(nil)
        }
        if sessions.isEmpty {
            epoch = UUID()
            lookup?.cancel()
            lookup = nil
            retries = 0
            session.closing = link
            link?.close(reason: closeReason)
            link = nil
        }
    }

    func forward(_ data: Data, from source: PlankRelaySessionBridge) {
        guard owner === source else { return }
        link?.forwardHostFrame(data, from: source)
    }

    private func connect() {
        guard owner != nil, link == nil, lookup == nil else { return }
        let request = UUID()
        epoch = request
        let attempt = retries
        lookup = Task { [weak self] in
            let result = await Self.resolve(attempt)
            guard let self, !Task.isCancelled else { return }
            self.queue.async {
                guard request == self.epoch else { return }
                self.lookup = nil
                guard let target = self.owner else { return }
                guard let result else {
                    target.reportState("Check the selected relay and its connection in Settings.")
                    target.reportUSB("Relay unavailable")
                    target.reportLink(.failed)
                    self.retry(request)
                    return
                }
                guard let candidate = try? PlankRelayLiveLink(
                    queue: self.queue, endpoint: result.endpoint, label: result.label,
                    bluetoothIdentifier: result.bluetooth, clientPrivateKey: result.key, relayPublicKey: result.pin,
                    onUnexpectedClose: { [weak self] reason in
                        guard let self, self.epoch == request else { return }
                        self.link = nil
                        let wasReady = self.owner?.ready == true
                        self.owner?.ready = false
                        self.owner?.reportLink(.closed(wasReady: wasReady))
                        self.owner?.reportState("Relay disconnected. Reconnecting…")
                        self.owner?.reportUSB(reason == .sessionReplaced
                            ? "Update the Linux relay for keyboard and mouse." : "Relay disconnected")
                        if reason != .sessionReplaced || self.owner?.wantsTablet == true { self.retry(request) }
                    }
                ) else {
                    target.reportLink(.failed)
                    self.retry(request)
                    return
                }
                self.link = candidate
                target.preflight.beginRelayConnection()
                candidate.select(target)
                candidate.start()
            }
        }
    }

    func connected(_ session: PlankRelaySessionBridge) {
        if session === owner { retries = 0 }
    }

    private func retry(_ request: UUID) {
        let delay = 1 << min(retries, 4)
        retries += 1
        queue.asyncAfter(deadline: .now() + .seconds(delay)) { [self] in
            if epoch == request { connect() }
        }
    }

    private struct Endpoint: Sendable {
        let endpoint: NWEndpoint?
        let bluetooth: UUID?
        let label: String
        let pin: Data
        let key: Data
    }

    private static func resolve(_ attempt: Int) async -> Endpoint? {
        let registry = PlankRelayKeys.relayRegistry()
        guard registry.selection != .off, let key = try? PlankRelayKeys.clientPrivateKey() else { return nil }
        switch registry.selection {
        case .off: return nil
        case .relay:
            guard let relay = registry.activeRelay, let pin = PlankRelayKeys.pinnedKey(for: relay) else { return nil }
            let routes = await PlankRelayDiscovery.destinations(for: relay, pin: pin)
            guard !routes.isEmpty, !Task.isCancelled else { return nil }
            let route = routes[attempt % routes.count]
            switch route {
            case let .network(host, port, label):
                return Endpoint(endpoint: .hostPort(host: host, port: port), bluetooth: nil,
                                label: label, pin: pin, key: key)
            case let .bluetooth(identifier):
                return Endpoint(endpoint: nil, bluetooth: identifier, label: route.label, pin: pin, key: key)
            }
        case .earlierPairing:
            guard let saved = PlankRelayKeys.savedConnection(preferManualFallback: attempt % 2 == 1),
                  let pin = try? PlankRelayKeys.read(saved.account), pin.count == 32 else { return nil }
            return Endpoint(endpoint: saved.endpoint, bluetooth: nil, label: "Network", pin: pin, key: key)
        }
    }
}

/// A single desktop owns only its own input queue and device state. Only the
/// active desktop is eligible to receive records on the shared encrypted link.
final class PlankRelaySessionBridge: @unchecked Sendable {
    static var hasOpenLink: Bool { PlankRelayHub.shared.hasLink }
    private let hub = PlankRelayHub.shared
    fileprivate let id = UUID()
    let inputQueue: PlankInputQueue
    let preflight: PlankWacomPreflight
    let reportState: @Sendable (String) -> Void
    let reportLink: @Sendable (PlankRelayLinkEvent) -> Void
    let reportUSB: @Sendable (String) -> Void
    let usbMask: UInt8
    fileprivate var closing: PlankRelayLiveLink?
    fileprivate var started = false
    fileprivate var focused = false
    fileprivate var ended = false
    private(set) var features: UInt32 = 0
    private(set) var wantsTablet = false
    var ready = false
    private var lastGeneration: UInt16?
    private var usb = PlankRelayInput()
    var devices: UInt8 { usbMask | (wantsTablet ? 1 : 0) }

    init(inputQueue: PlankInputQueue, preflight: PlankWacomPreflight, usbMask: UInt8,
         reportUSB: @escaping @Sendable (String) -> Void,
         reportLink: @escaping @Sendable (PlankRelayLinkEvent) -> Void,
         reportState: @escaping @Sendable (String) -> Void) {
        self.inputQueue = inputQueue
        self.preflight = preflight
        self.usbMask = usbMask
        self.reportUSB = reportUSB
        self.reportLink = reportLink
        self.reportState = reportState
    }

    func startIfPaired(hostFeatures: UInt32, tablet: Bool = true) {
        hub.queue.async { [self] in
            guard !ended else { return }
            features = hostFeatures
            wantsTablet = tablet && hostFeatures & PlankHostFeature.tabletRelayRequired == PlankHostFeature.tabletRelayRequired
            started = true
            hub.update(self, force: true)
        }
    }

    func setActive(_ next: Bool) {
        hub.queue.async { [self] in
            guard !ended, focused != next else { return }
            focused = next
            hub.update(self)
        }
    }

    func pause() {
        hub.queue.async { [self] in
            guard !ended, wantsTablet else { return }
            wantsTablet = false
            hub.update(self, force: true, closeReason: .continueWithoutTablet)
        }
    }

    func resume(hostFeatures: UInt32) { startIfPaired(hostFeatures: hostFeatures) }

    func close(reason: PlankRelayCloseReason) {
        hub.queue.async { [self] in
            guard !ended else { return }
            ended = true
            hub.update(self, closeReason: reason)
        }
    }

    func waitForClose() async {
        let link: PlankRelayLiveLink? = await withCheckedContinuation { completion in
            hub.queue.async { [self] in completion.resume(returning: closing) }
        }
        await link?.waitForClose()
    }

    func updateCanvas(width: Int, height: Int, sensitivity: Double) {
        guard usbMask & 4 != 0 else { return }
        hub.queue.async { [self] in
            if usb.width != width || usb.height != height { usb.penMoved() }
            usb.width = width
            usb.height = height
            usb.sensitivity = sensitivity
        }
    }

    func cursor(x: Int, y: Int) {
        guard usbMask & 4 != 0 else { return }
        hub.queue.async { [self] in usb.cursor = CGPoint(x: x, y: y) }
    }

    func receiveUSB(_ data: Data) -> Bool {
        let old = usb.present
        guard focused, !ended, usb.receive(data, allowed: usbMask, emit: inputQueue.appendUSB) else { return false }
        if usb.present != old { updateUSBStatus() }
        return !inputQueue.isStopped
    }

    func updateUSBStatus(routed: Bool = true) {
        ready = true
        hub.connected(self)
        guard usbMask != 0 else { return }
        guard routed else {
            reportUSB("Update the Linux relay for keyboard and mouse.")
            return
        }
        var labels: [String] = []
        if usbMask & 2 != 0 { labels.append(usb.present & 2 != 0 ? "Keyboard connected" : "Keyboard unavailable") }
        if usbMask & 4 != 0 { labels.append(usb.present & 4 != 0 ? "Mouse connected" : "Mouse unavailable") }
        reportUSB(labels.joined(separator: " · "))
    }

    func releaseDevices() {
        usb.reset(emit: inputQueue.appendUSB)
        if usbMask != 0 { reportUSB("USB devices paused") }
    }

    func acceptGeneration(_ generation: UInt16) -> Bool {
        guard !ended, focused, wantsTablet, generation != lastGeneration else { return false }
        lastGeneration = generation
        return true
    }

    func forwardHostFrame(_ frame: Data) {
        hub.queue.async { [self] in hub.forward(frame, from: self) }
    }

    func deliverTabletFrame(_ frame: Data) -> Bool {
        guard !ended, focused, wantsTablet, frame.count >= 8 else { return false }
        let type = UInt16(frame[6]) | UInt16(frame[7]) << 8
        if type == 3 {
            guard preflight.snapshot.ready else { return true }
            usb.penMoved()
        }
        if type == 9 || type == 13 {
            inputQueue.append(.rawHid(frame))
            return !inputQueue.isStopped
        }
        return inputQueue.offerRelayFrame(frame)
    }

    func diagnosticSummary() -> String {
        hub.queue.sync { "relay active=\(focused) tablet=\(wantsTablet) ended=\(ended)" }
    }
}
