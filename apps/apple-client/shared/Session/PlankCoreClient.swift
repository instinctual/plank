import Combine
import Foundation

enum ConnectionPhase: Equatable, Sendable {
    case idle
    case probing
    case needsCredentials(PlankHostIdentity)
    case authenticating(PlankHostIdentity)
    case authenticated(PlankHostIdentity, PlankAuthentication)
    case startingSession(PlankHostIdentity, PlankAuthentication)
    case streaming(PlankHostIdentity, PlankAuthentication, UInt64)
    case failed(String)
}

// A busy main actor only needs the newest decoded frame. Keep one pending
// delivery instead of scheduling a separate UI task for every video frame.
private final class PlankFrameMailbox: @unchecked Sendable {
    private let lock = NSLock()
    private var newest: PlankRenderedFrame?
    private var newestOfferedAt: UInt64 = 0
    private var deliveryScheduled = false

    func offer(_ frame: PlankRenderedFrame) -> Bool {
        lock.lock()
        let replacedPending = newest != nil
        newest = frame
        newestOfferedAt = DispatchTime.now().uptimeNanoseconds
        let shouldSchedule = !deliveryScheduled
        deliveryScheduled = true
        lock.unlock()
        PlankTimingCapture.shared.offered(replacedPending: replacedPending)
        return shouldSchedule
    }

    func takeNewest() -> PlankRenderedFrame? {
        lock.lock()
        let frame = newest
        let offeredAt = newestOfferedAt
        newest = nil
        deliveryScheduled = false
        lock.unlock()
        if frame != nil {
            PlankTimingCapture.shared.delivered(
                latencyNanos: DispatchTime.now().uptimeNanoseconds - offeredAt
            )
        }
        return frame
    }
}

#if !os(visionOS)
// The Mac and iPad receive workers only build statistics for a visible overlay.
private final class PlankVideoDiagnosticsGate: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = false

    var isEnabled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return enabled
    }

    func setEnabled(_ next: Bool) {
        lock.lock()
        enabled = next
        lock.unlock()
    }
}
#endif

// Presentation keeps only the newest completed shape and position. Reliable
// chunks/tablet feedback have already been processed on the control thread.
private final class PlankCursorMailbox: @unchecked Sendable {
    private let lock = NSLock()
    private var position: PlankRemoteCursor?
    private var shape: PlankRemoteCursorShape?
    private var deliveryScheduled = false

    func offer(_ update: PlankCursorUpdate) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        switch update {
        case let .position(next): position = next
        case let .shape(next): shape = next
        }
        let schedule = !deliveryScheduled
        deliveryScheduled = true
        return schedule
    }

    func takeNewest() -> [PlankCursorUpdate] {
        lock.lock()
        defer { lock.unlock() }
        var result: [PlankCursorUpdate] = []
        if let shape { result.append(.shape(shape)) }
        if let position { result.append(.position(position)) }
        self.position = nil
        self.shape = nil
        deliveryScheduled = false
        return result
    }
}

@MainActor
final class PlankCoreClient: ObservableObject {
#if PLANK_PENCIL_RELAY_RECEIVER
    lazy var pencilRelay = PlankPencilRelayReceiver(client: self)
    private var pencilKeyOwnership = PlankPencilKeyOwnership()
    func sendPencilRelayKeys(_ batch: [PlankControlKeyEvent]) -> Bool {
        guard pencilRelayCanDraw, pencilRelay.ownsPen,
              PlankPencilMessage.keys(batch).isValid else { return false }
        // Publish the ledger only after every ordered edge has queue capacity.
        var next = pencilKeyOwnership
        let events = batch.compactMap { edge in
            next.update(code: edge.code, pressed: edge.pressed, modifiers: edge.modifiers, source: .pad)
        }
        guard inputQueue.offerControlKeys(events) else { return false }
        pencilKeyOwnership = next; return true
    }
    func retirePencilRelayModifiers() {
        for event in pencilKeyOwnership.retirePad() {
            inputQueue.append(.key(code:event.code,pressed:event.pressed,modifiers:event.modifiers))
        }
    }
    func resetPencilKeyOwnership() { pencilKeyOwnership = .init() }
    private var runningPencilAllowed: Bool?
    var pencilRelaySourceAllowed: Bool {
#if PLANK_NATIVE_MAC_WACOM
        // Use the immutable running-session choice, not preferences changed
        // while a USB worker or registered Relay already owns the backend.
        return PlankMacTabletSource.allowsPencil(sessionActive: hasActiveDesktopSession,
            sessionSource: sessionNativeSource, savedSource: .saved)
#else
        if hasActiveDesktopSession, let runningPencilAllowed { return runningPencilAllowed }
        return PlankRelayKeys.relayRegistry().selection == .off
#endif
    }
    var pencilRelaySourceMessage: String {
#if PLANK_NATIVE_MAC_WACOM
        "Choose Apple Pencil shared from iPad as the tablet source before connecting."
#else
        "Turn Tablet Relay off before choosing an iPad Pencil."
#endif
    }
#if PLANK_NATIVE_MAC_WACOM
    private var pencilLocalControls = Set<UUID>()
    func setPencilLocalControls(_ presented: Bool, owner: UUID) {
        if presented { pencilLocalControls.insert(owner) } else { pencilLocalControls.remove(owner) }
        pencilRelay.sync()
    }
    var pencilRelayInputDetails: String {
        let streaming: Bool
        if case .streaming = phase { streaming = true } else { streaming = false }
        return "Pencil source: \(pencilRelaySourceAllowed ? "selected" : "unavailable") · Workstation support: \(hostSupportsNormalizedPen ? "yes" : "no")\nDesktop: \(streaming ? "streaming" : "not ready") · Focus: \(tabletSceneActive ? "active" : "paused")\nLocal control pauses: \(pencilLocalControls.count) · Closing: \(isClosingSession ? "yes" : "no")"
    }
#endif
    var pencilRelayCanDraw: Bool {
        guard pencilRelaySourceAllowed, hostSupportsNormalizedPen, tabletSceneActive,
              !isClosingSession else { return false }
#if PLANK_NATIVE_MAC_WACOM
        guard pencilLocalControls.isEmpty else { return false }
#endif
        if case .streaming = phase { return true }; return false
    }
    func sendPencilRelayPen(_ pen: PlankNormalizedPen) -> Bool {
        guard pencilRelayCanDraw, pencilRelay.ownsPen else { return false }
        return inputQueue.offerPencilRelayPen(pen)
    }
    func sendPencilRelayRightClick(x: Float, y: Float, width: Int, height: Int) -> Bool {
        guard pencilRelayCanDraw, pencilRelay.ownsPen, !pencilRelay.strokeActive,
              width > 1, height > 1, x.isFinite, y.isFinite,
              (0...1).contains(x), (0...1).contains(y) else { return false }
        return inputQueue.offerPencilRelayRightClick(
            x:UInt16(clamping:Int((x * Float(width-1)).rounded())),
            y:UInt16(clamping:Int((y * Float(height-1)).rounded())),
            maximumX:UInt16(clamping:width-1),maximumY:UInt16(clamping:height-1))
    }
    func retirePencilRelayPen(_ pen: PlankNormalizedPen) {
        guard pen.phase == .cancel || pen.phase == .leave else { return }
        inputQueue.append(.pen(pen))
    }
#endif
    @Published private(set) var phase: ConnectionPhase = .idle
    @Published private(set) var isClosingSession = false
    @Published private(set) var frameDimensions: PlankFrameDimensions?
    @Published private(set) var sessionTopology: PlankTopology?
    @Published private(set) var sessionLocalDisplayLayout: PlankLocalDisplayLayout?
    @Published private(set) var audioWarning: String?
    /// The running session's live encoder target; nil outside a session.
    @Published private(set) var liveBitrate: PlankLiveBitrateStatus?
    @Published private(set) var activeHostID: HostBookmark.ID?
    var canRetrySession: Bool {
        httpClient != nil && lastIdentity != nil && lastAuthentication != nil
    }
#if PLANK_TABLET_RELAY
    @Published private(set) var tabletConnectionCheck: PlankTabletAvailability?
    private var tabletCheckTask: Task<Void, Never>?
    private var skipRelayForDesktop = false
    @Published private(set) var usbInputStatus: PlankUSBInputStatus = .paused
    @Published private(set) var checkingTabletAgain = false
    @Published private(set) var tabletRelayStatus = "Choose a Tablet Relay in Settings."
    @Published private(set) var tabletPreflightSummary = "No active Wacom preflight."
    @Published private(set) var waitingForTablet = false
    @Published private(set) var showingTabletWaitScreen = false
    @Published private(set) var tabletSetupStage = PlankTabletSetupStage.checkingHost
    @Published private(set) var tabletWaitWindow: ClosedRange<Date>?
    @Published private(set) var tabletTimeoutNotice: String?
    var tabletReady: Bool { tabletRelayLink == .connected && tabletInputPolicy.forwardsTabletReports }
    var tabletStatusTitle: String {
        if tabletReady { return "Ready" }
        if tabletInputPolicy.bypassed { return "Off" }
        if tabletRelayLink == .unavailable && !waitingForTablet { return "Unavailable" }
        if waitingForTablet || tabletRelayLink == .connected { return "Waiting" }
        return tabletRelayLink == .connecting ? "Connecting" : "Inactive"
    }
    /// What the last or current session observed about the drawing link.
    /// Settings derives Connected/Unavailable from this, never from intent.
    @Published private(set) var tabletRelayLink: PlankRelayLinkObservation = .none
    @Published private(set) var tabletRelayTransport: String?
    private var tabletRelayLinkTracker = PlankRelayLinkTracker()
#endif

#if PLANK_NATIVE_MAC_WACOM
    private var nativeWacom: PlankMacWacomSession?
    private var sessionNativeSource = PlankMacTabletSource.off
#endif
    private var latestFrame: PlankRenderedFrame?
    private var remoteCursor: PlankRemoteCursor?
    private var remoteCursorShape: PlankRemoteCursorShape?
    private let videoSurfaces = PlankVideoSurfaces()

    @Published var identityChange: PlankHostTrust.Change?
    @Published private(set) var takeoverRequest: PlankSessionTakeover?
    private var httpClient: PlankHTTPClient?
    private var lastIdentity: PlankHostIdentity?
    private var connectedHost: HostBookmark?
    // The display setup and greeter steps share one startup deadline.
    // An established desktop never recovers with a password.
    private var transitionExpiry: Task<Void, Never>?
    private var transitionCredentials: PlankStartupSignIn? {
        didSet {
            transitionExpiry?.cancel()
            guard let deadline = transitionCredentials?.budget.deadline else { transitionExpiry = nil; return }
            transitionExpiry = Task { [weak self] in
                do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
                guard !Task.isCancelled else { return }
                self?.transitionCredentials = nil
            }
        }
    }
    private var resumePresentation: PlankDesktopPresentation = .combinedWindow
    private var resumeLayout: PlankLocalDisplayLayout?
    private var lastAuthentication: PlankAuthentication?
    private var inputQueue = PlankInputQueue()
    private var tabletSceneActive = false
    private var streamTask: Task<Void, Never>?
    private var stoppingStreamTask: Task<Void, Never>?
    private var streamGeneration = UUID()
    let toolbarMetrics = PlankToolbarMetrics()
    private(set) var activeVideo: PlankVideoSelection?
    private(set) var activePayload: UInt32?
    private(set) var activeRoute: String?
    @Published private var recovery = PlankSessionRecovery()
    private var reconnectTask: Task<Void, Never>?
    private var reconnectExpiry: Task<Void, Never>?
    @Published private var openingDesktop = false
    @Published private(set) var preparingMacDisplay = false
    var waitingForWorkstation: Bool { recovery.waiting || openingDesktop || preparingMacDisplay }
    var workstationStatus: String {
        if preparingMacDisplay { return "Preparing workstation display…" }
        return openingDesktop ? "Opening your desktop…" : "Waiting for Workstation…"
    }
#if !os(visionOS)
    private let videoDiagnostics = PlankVideoDiagnosticsGate()
    @Published private(set) var videoDiagnosticsEnabled = false
    @Published private(set) var videoDiagnosticText = "Video starting…"
    @Published private(set) var audioDiagnosticText = "Audio starting…"
#endif
    private var liveBitrateController: PlankLiveBitrate?
    @Published private(set) var hostSupportsNormalizedPen = false
    private var tabletHostFeatures: UInt32 = 0
    private var hostSupportsTabletRelay: Bool {
        tabletHostFeatures & PlankHostFeature.tabletRelayRequired == PlankHostFeature.tabletRelayRequired
    }
#if PLANK_TABLET_RELAY
    private var tabletBridge: PlankRelaySessionBridge?
    private var stoppingTabletBridge: PlankRelaySessionBridge?
    private var tabletPreflightSequence: UInt64 = 0
    private var tabletInputPolicy = PlankTabletInputPolicy()
    // The countdown and the timeout always describe the same wait.
    private var tabletWaitTimeoutID = UUID() {
        didSet { tabletWaitWindow = nil }
    }
#endif

    var hasActiveDesktopSession: Bool {
        switch phase {
        case .startingSession, .streaming: true
        default: false
        }
    }

    var liveBookmarkID: UUID? { hasActiveDesktopSession ? activeHostID : nil }

    func sessionPolicy(for host: HostBookmark) -> PlankBookmarkSessionPolicy {
        PlankBookmarkSessionPolicy(bookmark: host, liveID: liveBookmarkID, closing: isClosingSession)
    }

    /// Changes only the running session's encoder target; the bookmark's
    /// startup target is untouched, as on the desktop Client.
    func chooseLiveBitrate(_ kbps: Int, final: Bool) {
        liveBitrateController?.choose(kbps, final: final)
    }

#if !os(visionOS)
    func setVideoDiagnosticsEnabled(_ enabled: Bool) {
        videoDiagnosticsEnabled = enabled
        videoDiagnostics.setEnabled(enabled)
    }
#endif

#if PLANK_TABLET_RELAY
    private func updateTabletPreflight(_ snapshot: PlankWacomPreflightSnapshot,
                                      generation: UUID) {
        // A Relay can disappear while a drag or key is held. Release what the
        // Host has already seen before blocking new user input.
        tabletSetupStage = snapshot.stage
        let wasWaiting = tabletInputPolicy.waitsForTablet
        let wasUnavailable = tabletInputPolicy.shouldContinueWhenUnavailable
        for release in tabletInputPolicy.updatePreflight(
            ready: snapshot.ready,
            relayAttached: snapshot.gates[.deviceOwnership] == .passed
        ) {
            switch release {
            case let .mouse(number):
                inputQueue.append(.button(number: number, pressed: false))
            case let .key(code, modifiers):
                inputQueue.append(.key(code: code, pressed: false, modifiers: modifiers))
            }
        }
        waitingForTablet = tabletInputPolicy.waitsForTablet
        showingTabletWaitScreen = tabletInputPolicy.showsBlockingOverlay
        if !tabletInputPolicy.shouldContinueWhenUnavailable {
            tabletWaitTimeoutID = UUID()
        } else if (!wasWaiting || !wasUnavailable) && hostSupportsTabletRelay && tabletSceneActive {
            scheduleTabletAvailabilityGrace(generation: generation)
        }
    }

    func skipTabletCheck() {
        guard case .probing = phase, tabletConnectionCheck != nil else { return }
        skipRelayForDesktop = true
        tabletCheckTask?.cancel()
    }

    var canCheckTabletAgain: Bool {
        guard case .streaming = phase, !isClosingSession, hostSupportsTabletRelay,
              !checkingTabletAgain, tabletBridge != nil, tabletInputPolicy.canRetry else { return false }
        return true
    }

    var tabletConnectAction: String {
        skipRelayForDesktop && connectedHost?.useWacomRelay == false ? "Connect Wacom" : "Check Again"
    }

    func checkTabletAgain() {
        guard canCheckTabletAgain, let bridge = tabletBridge else { return }
        let generation = streamGeneration
        checkingTabletAgain = true
        skipRelayForDesktop = false
        tabletTimeoutNotice = nil
        tabletRelayStatus = "Checking the Wacom connection…"
        tabletInputPolicy.retry()
        applyRelayLink(.sessionStarted(configured: true))
        bridge.pause()
        Task { [weak self] in
            await bridge.waitForClose()
            guard let self, generation == self.streamGeneration, self.tabletBridge === bridge,
                  self.checkingTabletAgain, !self.isClosingSession else { return }
            bridge.resume(hostFeatures: self.tabletHostFeatures)
        }
    }

    func continueWithoutTablet() {
        guard tabletInputPolicy.waitsForTablet else { return }
        skipRelayForDesktop = true
        continueWithoutTablet(status: "Continuing this session without Wacom.")
    }

    /// A previous failure describes the previous Relay. Forget it when the
    /// selection changes outside a session; a live session keeps its evidence.
    func clearTabletRelayObservation() {
        switch phase {
        case .startingSession, .streaming: return
        default:
            tabletRelayLinkTracker = PlankRelayLinkTracker()
            tabletRelayLink = tabletRelayLinkTracker.observation
            tabletRelayTransport = tabletRelayLinkTracker.authenticatedRoute
        }
    }

    private func applyRelayLink(_ event: PlankRelayLinkEvent) {
        tabletRelayLinkTracker.apply(event)
        tabletRelayLink = tabletRelayLinkTracker.observation
        tabletRelayTransport = tabletRelayLinkTracker.authenticatedRoute
    }

    private func continueWithoutTablet(status: String) {
        guard tabletInputPolicy.waitsForTablet else { return }
        tabletInputPolicy.continueWithoutTablet()
        finishContinuingWithoutTablet(status: status)
    }

    private func finishContinuingWithoutTablet(status: String, timedOut: Bool = false) {
        tabletWaitTimeoutID = UUID()
#if PLANK_NATIVE_MAC_WACOM
        PlankMacWacomSession.retireForSession(&nativeWacom)
#endif
        // Retain the desktop's bridge and Host callbacks for an explicit retry.
        checkingTabletAgain = false
        tabletBridge?.pause()
        // This end is deliberate. Drop the authenticated route immediately
        // and ignore late callbacks from the bridge being torn down.
        applyRelayLink(timedOut ? .failed : .sessionEnded)
        tabletRelayStatus = status
        waitingForTablet = false
        showingTabletWaitScreen = false
    }

    private func scheduleTabletAvailabilityGrace(generation: UUID) {
        guard tabletSceneActive, tabletInputPolicy.shouldContinueWhenUnavailable else { return }
        let timeoutID = UUID()
        tabletWaitTimeoutID = timeoutID
        let bluetooth = PlankRelayKeys.relayRegistry().activeRelay?.connectionRoutes.contains {
            if case .bluetooth = $0 { return true }; return false
        } ?? false
        let grace = PlankRelayConnectionTiming.availabilityGraceSeconds(bluetooth: bluetooth)
        let now = Date()
        tabletWaitWindow = now...now.addingTimeInterval(TimeInterval(grace))
        NSLog("PLANK tablet availability grace: transport=%@ seconds=%d", bluetooth ? "Bluetooth" : "network", grace)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(grace))
            guard let self, !Task.isCancelled,
                  self.streamGeneration == generation,
                  self.tabletWaitTimeoutID == timeoutID,
                  self.waitingForTablet,
                  self.tabletSceneActive,
                  self.tabletInputPolicy.shouldContinueWhenUnavailable else { return }
            switch self.tabletInputPolicy.expireAvailabilityGrace(relayConnected: self.tabletRelayLink == .connected) {
            case .none:
                return
            case .continueWithoutTablet:
                let status = "Relay unavailable. Wake your Wacom and choose Check Again in the Pen menu."
                self.finishContinuingWithoutTablet(status: status, timedOut: true)
                self.tabletTimeoutNotice = status
                try? await Task.sleep(for: .seconds(5))
                if self.streamGeneration == generation { self.tabletTimeoutNotice = nil }
            case .keepRecovering:
                // The Wacom can sleep during sign-in, before its first Host
                // acknowledgement. Keep the authenticated link alive for wake.
                self.tabletWaitTimeoutID = UUID()
                self.waitingForTablet = false
                self.showingTabletWaitScreen = false
                self.tabletRelayStatus = "Wake your Wacom to reconnect. Mouse and keyboard remain available."
                NSLog("PLANK tablet recovery: availability grace expired; keeping Relay recovery active")
            }
        }
    }
#endif

#if os(visionOS)
    private var controlsPresented = false

    func setSessionControlsPresented(_ presented: Bool) {
        controlsPresented = presented
        inputQueue.setDesktopInput(tabletSceneActive, controlsPresented: presented)
    }
#endif

    func setTabletActive(_ active: Bool) {
        let wasActive = tabletSceneActive
        tabletSceneActive = active
#if os(visionOS)
        inputQueue.setDesktopInput(active, controlsPresented: controlsPresented)
        PlankAudioOutput.shared.focus(inputQueue.audioID, active: active)
#endif
#if PLANK_TABLET_RELAY
        tabletBridge?.setActive(active)
#if PLANK_PENCIL_RELAY_RECEIVER
        pencilRelay.sync()
#endif
#if PLANK_NATIVE_MAC_WACOM
        if hostSupportsTabletRelay { nativeWacom?.setActive(active) }
#endif
        if !active { tabletWaitTimeoutID = UUID() }
        if active && !wasActive && hostSupportsTabletRelay && waitingForTablet {
            scheduleTabletAvailabilityGrace(generation: streamGeneration)
        }
#endif
    }

    func connect(to host: HostBookmark, approving change: PlankHostTrust.Change? = nil) async {
        guard !isClosingSession else { return }
        switch phase {
        case .probing, .authenticating, .startingSession, .streaming:
            return
        default:
            break
        }
        if let change {
            guard host.sameDestination(as: connectedHost), change.endpoint == host.endpoint else { return }
        }
        clearSignIn()
        connectedHost = host
#if PLANK_TABLET_RELAY
        // The bookmark sets the initial choice. Pen can override it until
        // disconnect, including during a reconnect or greeter handoff.
        skipRelayForDesktop = !host.useWacomRelay
#endif
        activeHostID = host.id
        phase = .probing
        do {
            let client = try PlankHTTPClient(host: host)
            // The HTTP object identifies this exact attempt, including a
            // second probe of the same address after a bookmark edit.
            httpClient = client
            let identity: PlankHostIdentity
            do {
                identity = try await client.fetchServerInfo()
            } catch {
                guard client === httpClient else { return }
                throw error
            }
            guard client === httpClient else { return }
            try Task.checkCancellation()
            try client.prepareSignIn(approving: change)
            if let problem = host.videoProblem(mac: client.macHost) {
                throw PlankHTTPError.invalidResponse(problem)
            }
            let video = host.videoSelection(mac: client.macHost)
            let supported = await PlankVideoProbe.shared.supports(video)
            guard client === httpClient else { return }
            try Task.checkCancellation()
            guard supported else {
                throw PlankHTTPError.invalidResponse(
                    "This device could not decode \(video.profile.title) in hardware. Choose another encoding profile in Video.")
            }
#if PLANK_TABLET_RELAY
            // Do not collect a password or spend the greeter handoff budget
            // while a paired Wacom sleeps. Reconnects do not repeat this gate.
            // A second desktop reuses this app's authenticated drawing link.
            // Its own lease would otherwise look like a busy external client.
            if (!skipRelayForDesktop || host.usbInputMask != 0) && !PlankRelaySessionBridge.hasOpenLink {
                let check = Task { [weak self] in
                    if PlankTabletStatusProbe.selectedRelay() == nil {
                        await PlankRelayHandoffInbox.shared.connectFirstUSB()
                    }
                    // A keyboard-only session never waits for Wacom readiness.
                    guard self?.skipRelayForDesktop == false else { return }
                    await PlankTabletAvailability.wait(
                        selected: PlankTabletStatusProbe.selectedRelay, check: PlankTabletStatusProbe.check
                    ) { status in
                        if self?.tabletConnectionCheck != status { self?.tabletConnectionCheck = status }
                    }
                }
                tabletCheckTask = check
                await withTaskCancellationHandler { await check.value } onCancel: { check.cancel() }
                guard client === httpClient else { return }
                tabletCheckTask = nil
                tabletConnectionCheck = nil
                try Task.checkCancellation()
            }
#endif
            lastIdentity = identity
            phase = .needsCredentials(identity)
        } catch {
            clearSignIn()
            if let change = error as? PlankHostTrust.Change {
                identityChange = change
                phase = .failed("The workstation identity changed. Verify it before signing in.")
            } else {
                phase = .failed(Self.message(for: error))
            }
        }
    }

    private func clearSignIn() {
        takeoverRequest = nil
#if PLANK_TABLET_RELAY
        tabletCheckTask?.cancel()
        tabletCheckTask = nil
        tabletConnectionCheck = nil
        skipRelayForDesktop = false
#endif
        cancelRecovery()
        httpClient?.cancel()
        httpClient = nil
        identityChange = nil
        lastIdentity = nil
        lastAuthentication = nil
        transitionCredentials = nil
    }

    func invalidateBookmark(_ old: HostBookmark, replacingWith edited: HostBookmark? = nil) {
        guard activeHostID == old.id, !hasActiveDesktopSession,
              edited?.sameDestination(as: connectedHost) != true || edited?.video != connectedHost?.video ||
              edited?.usbInputMask != connectedHost?.usbInputMask ||
              edited?.useWacomRelay != connectedHost?.useWacomRelay else { return }
        reset()
    }

    func matchesDestination(_ host: HostBookmark) -> Bool {
        host.sameDestination(as: connectedHost)
    }

    // Changing a selection may cancel a pending sign-in, never a live desktop.
    func cancelPendingSignIn(for host: HostBookmark) {
        guard matchesDestination(host) else { return }
        switch phase {
        case .probing, .needsCredentials, .authenticating: reset()
        case .failed where identityChange != nil: reset()
        default: break
        }
    }

    func startSession(displaySize: SpatialDisplaySize, frameRate: Int, videoBitrateKbps: Int,
                      secondDisplaySize: SpatialDisplaySize? = nil,
                      presentation: PlankDesktopPresentation = .combinedWindow,
                      localDisplayLayout: PlankLocalDisplayLayout? = nil,
                      interactiveSignIn: Bool = false) {
        guard !isClosingSession else { return }
        guard let httpClient,
              let identity = lastIdentity,
              var connectedHost,
              case let .authenticated(_, authentication) = phase else {
            phase = .failed("The workstation session is no longer ready.")
            return
        }

        guard PlankTopology.validCanvas(first: displaySize, second: secondDisplaySize) else {
            phase = .failed("The two display widths must total no more than 8192 pixels.")
            return
        }
        resumePresentation = presentation
        resumeLayout = localDisplayLayout
        connectedHost.secondDisplaySize = secondDisplaySize
        sessionTopology = nil
        sessionLocalDisplayLayout = nil
        latestFrame = nil; frameDimensions = nil
        videoSurfaces.frame(nil); videoSurfaces.cursor(nil); videoSurfaces.shape(nil)
        connectedHost.spatialDisplaySize = displaySize
        connectedHost.streamFrameRate = StreamFrameRate.normalized(frameRate)
        connectedHost.videoBitrateKbps = StreamBitrate.normalized(videoBitrateKbps)
        self.connectedHost = connectedHost
        resetStatistics()
        cancelRecovery()
        let previousStreamTask = streamTask ?? stoppingStreamTask
        previousStreamTask?.cancel()
#if PLANK_TABLET_RELAY
        let previousTabletBridge = tabletBridge ?? stoppingTabletBridge
        previousTabletBridge?.close(reason: .sessionReplaced)
        stoppingTabletBridge = previousTabletBridge
        tabletBridge = nil
#endif
#if PLANK_PENCIL_RELAY_RECEIVER
        pencilRelay.endDesktop()
#endif
        inputQueue.stop()
        inputQueue = PlankInputQueue()
        remoteCursor = nil
        remoteCursorShape = nil
        hostSupportsNormalizedPen = false
        tabletHostFeatures = 0
#if PLANK_TABLET_RELAY
        checkingTabletAgain = false
        tabletPreflightSummary = "Waiting for Host and Relay checks…"
        tabletPreflightSequence = 0
        tabletSetupStage = .checkingHost
        tabletTimeoutNotice = nil
        tabletWaitTimeoutID = UUID()
        showingTabletWaitScreen = false
#endif
#if os(visionOS)
        inputQueue.setDesktopInput(tabletSceneActive, controlsPresented: controlsPresented)
        if tabletSceneActive { PlankAudioOutput.shared.focus(inputQueue.audioID, active: true) }
#endif
        let sessionInputQueue = inputQueue
        streamGeneration = UUID()
        let generation = streamGeneration
#if PLANK_TABLET_RELAY
        // GNOME may bind its first pointer interaction before the redirected
        // tablet appears. Present the video immediately, but let a saved Relay
        // attach before forwarding mouse input into that desktop session.
#if PLANK_NATIVE_MAC_WACOM
        sessionNativeSource = PlankMacTabletSource.saved
        // A directly connected USB tablet has its own input path.
        if sessionNativeSource.usesUSB { skipRelayForDesktop = false }
        let relayConfigured = sessionNativeSource.usesUSB ||
            (sessionNativeSource.usesRegisteredRelay && PlankRelayKeys.sessionRelayConfigured())
#else
        let relayConfigured = PlankRelayKeys.sessionRelayConfigured()
#endif
        tabletInputPolicy.begin(hasPairedTablet: relayConfigured, connectAtStart: !skipRelayForDesktop)
        if !relayConfigured {
            tabletRelayStatus = "Choose a Tablet Relay in Settings to use a Wacom."
        } else if skipRelayForDesktop {
            tabletRelayStatus = "Wacom is off for this session."
        } else {
            tabletRelayStatus = "Waiting for Host tablet support…"
        }
        waitingForTablet = tabletInputPolicy.waitsForTablet
        applyRelayLink(.sessionStarted(configured: relayConfigured && !skipRelayForDesktop))
#endif
#if PLANK_PENCIL_RELAY_RECEIVER && !PLANK_NATIVE_MAC_WACOM
        runningPencilAllowed = PlankRelayKeys.relayRegistry().selection == .off
#endif
        phase = .startingSession(identity, authentication)
        streamTask = Task { [weak self] in
            guard let self else { return }
            // Wait for the previous transport to send its disconnect and
            // release the Host reservation and the old Relay link before
            // opening another data plane.
            await previousStreamTask?.value
#if PLANK_TABLET_RELAY
            await previousTabletBridge?.waitForClose()
            if self.stoppingTabletBridge === previousTabletBridge {
                self.stoppingTabletBridge = nil
            }
#endif
            guard !Task.isCancelled, self.streamGeneration == generation else { return }
            let confirmTakeover: PlankConfirmTakeover?
            if interactiveSignIn {
                let name = connectedHost.name
                confirmTakeover = { [weak self] in
                    guard let self, self.streamGeneration == generation, self.httpClient === httpClient,
                          case .startingSession = self.phase, self.takeoverRequest == nil else {
                        throw CancellationError()
                    }
                    let request = PlankSessionTakeover(workstation: name)
                    self.takeoverRequest = request
                    defer { if self.takeoverRequest === request { self.takeoverRequest = nil } }
                    try await request.wait()
                    guard self.streamGeneration == generation, self.httpClient === httpClient,
                          self.takeoverRequest === request else { throw CancellationError() }
                }
            } else {
                confirmTakeover = nil
            }
            await runSession(
                httpClient: httpClient,
                confirmTakeover: confirmTakeover,
                identity: identity,
                authentication: authentication,
                connectedHost: connectedHost,
                presentation: presentation,
                localDisplayLayout: localDisplayLayout,
                inputQueue: sessionInputQueue,
                generation: generation
            )
        }
        stoppingStreamTask = nil
    }

    func retrySession(displaySize: SpatialDisplaySize, frameRate: Int, videoBitrateKbps: Int,
                      secondDisplaySize: SpatialDisplaySize? = nil) {
        guard !isClosingSession else { return }
        guard let identity = lastIdentity, let authentication = lastAuthentication else { return }
        phase = .authenticated(identity, authentication)
        startSession(displaySize: displaySize, frameRate: frameRate,
                     videoBitrateKbps: videoBitrateKbps, secondDisplaySize: secondDisplaySize)
    }

    private func runSession(
        httpClient: PlankHTTPClient,
        confirmTakeover: PlankConfirmTakeover?,
        identity: PlankHostIdentity,
        authentication: PlankAuthentication,
        connectedHost: HostBookmark,
        presentation: PlankDesktopPresentation,
        localDisplayLayout: PlankLocalDisplayLayout?,
        inputQueue: PlankInputQueue,
        generation: UUID
    ) async {
#if PLANK_TABLET_RELAY
        let preflight = PlankWacomPreflight(
            clientVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            hostVersion: identity.version,
            onChange: { [weak self] snapshot in
                Task { @MainActor [weak self] in
                    guard let self, self.streamGeneration == generation,
                          snapshot.sequence > self.tabletPreflightSequence else { return }
                    self.tabletPreflightSequence = snapshot.sequence
                    self.tabletPreflightSummary = snapshot.summary
                    self.updateTabletPreflight(snapshot, generation: generation)
                }
            }
        )
        let startRelay = tabletInputPolicy.waitsForTablet
        let usbMask = connectedHost.usbInputMask
        usbInputStatus = usbMask == 0 ? .paused : .connecting

        let sessionTabletBridge = PlankRelaySessionBridge(
            inputQueue: inputQueue, preflight: preflight, usbMask: usbMask,
            reportUSB: { [weak self] status in
                Task { @MainActor [weak self] in
                    guard let self, self.streamGeneration == generation, usbMask != 0 else { return }
                    self.usbInputStatus = status
                }
            },
            reportLink: { [weak self] event in
                Task { @MainActor [weak self] in
                    guard let self, self.streamGeneration == generation, self.tabletBridge != nil else { return }
                    guard !self.tabletInputPolicy.bypassed || usbMask != 0 else { return }
                    self.applyRelayLink(event)
                    switch event {
                    case .failed, .closed, .ready: self.checkingTabletAgain = false
                    default: break
                    }
                }
            }
        ) {
            [weak self] status in
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == generation, self.tabletBridge != nil else { return }
                if !self.tabletInputPolicy.bypassed { self.tabletRelayStatus = status }
            }
        }
#if PLANK_NATIVE_MAC_WACOM
        let localSource = sessionNativeSource
        let localWacom = localSource.usesUSB ? PlankMacWacomSession(input: inputQueue, preflight: preflight) : nil
        nativeWacom = localWacom
        tabletBridge = localSource.usesRegisteredRelay || usbMask != 0 ? sessionTabletBridge : nil
        tabletBridge?.setActive(tabletSceneActive)
        let sourceDiagnostics: @Sendable () -> String = { localWacom != nil ? "local USB Wacom" : sessionTabletBridge.diagnosticSummary() }
        let closePhysicalCapture: @Sendable () -> Void = { localWacom?.closeSynchronously() }
#else
        tabletBridge = sessionTabletBridge
        sessionTabletBridge.setActive(tabletSceneActive)
        let sourceDiagnostics: @Sendable () -> String = { sessionTabletBridge.diagnosticSummary() }
        let closePhysicalCapture: @Sendable () -> Void = {}
#endif
        defer {
            sessionTabletBridge.close(reason: .sessionEnded)
            stoppingTabletBridge = sessionTabletBridge
            if tabletBridge === sessionTabletBridge { tabletBridge = nil }
#if PLANK_NATIVE_MAC_WACOM
            if nativeWacom === localWacom { nativeWacom = nil }
            // Also cover metadata/launch failures before a transport exists.
            Task { await localWacom?.close() }
#endif
        }
#else
        let closePhysicalCapture: @Sendable () -> Void = {}
#endif
        var greeter: PlankLinuxGreeter?
        do {
            let frameMailbox = PlankFrameMailbox()
            let cursorMailbox = PlankCursorMailbox()
            let host = connectedHost.address.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            let network = try await PlankNetwork.resolve(
                host: host, port: connectedHost.port, configured: PlankNetwork.preference()
            )
            let transportHost = network.host
            let udpPayloadMTU = network.payload
            NSLog("PLANK %@", network.summary)
            let (activeAuthentication, topology, launch) = try await prepareStream(
                client: httpClient, authentication: authentication, host: connectedHost,
                presentation: presentation, localDisplayLayout: localDisplayLayout, mtu: udpPayloadMTU,
                confirmTakeover: confirmTakeover)
            if self.streamGeneration == generation {
                greeter = PlankLinuxGreeter(authentication: activeAuthentication,
                                            features: topology.featureFlags, launch: launch)
                if greeter != nil {
                    transitionCredentials?.reachedGreeter()
                } else {
                    transitionCredentials = nil
                }
                self.lastAuthentication = activeAuthentication
                self.activeVideo = launch.video
                self.activePayload = launch.udpPayloadMTU
                self.activeRoute = network.routeDescription
                self.recovery.begin(launch.wake)
                self.sessionLocalDisplayLayout = localDisplayLayout
                self.sessionTopology = topology
            }
            // Once launch has reserved the Host, enter the transport even if
            // cancellation arrived with the HTTP response. Its cancellation
            // handler then closes that fresh reservation cleanly.
#if PLANK_TABLET_RELAY
            let relayDiagnostics: @Sendable () -> String = {
                sourceDiagnostics()
            }
#else
            let relayDiagnostics: @Sendable () -> String = { "not built" }
#endif
            let sessionBitrate = PlankLiveBitrate(
                startupKbps: connectedHost.videoBitrateKbps
            ) { [weak self] status in
                Task { @MainActor [weak self] in
                    guard let self, self.streamGeneration == generation else { return }
                    self.liveBitrate = status
                }
            }
            if self.streamGeneration == generation {
                liveBitrateController = sessionBitrate
                liveBitrate = sessionBitrate.status
            }
            defer {
                if liveBitrateController === sessionBitrate {
                    liveBitrateController = nil
                    liveBitrate = nil
                }
            }
#if os(visionOS)
            // Keep the ten-second loss history current even while the toolbar is folded.
            let shouldReportProgress: @Sendable () -> Bool = { true }
            let onAudioProgress: (@Sendable (String) -> Void)? = nil
#else
            let shouldReportProgress: @Sendable () -> Bool = { [videoDiagnostics] in videoDiagnostics.isEnabled }
            let onAudioProgress: @Sendable (String) -> Void = { [weak self] summary in
                Task { @MainActor [weak self] in
                    guard let self, self.streamGeneration == generation, self.videoDiagnosticsEnabled else { return }
                    self.audioDiagnosticText = summary
                }
            }
#endif
            try await PlankSessionEngine().stream(
                host: transportHost,
                topology: topology,
                frameRate: connectedHost.streamFrameRate,
                encoderTargetKbps: connectedHost.videoBitrateKbps,
                launch: launch,
                inputQueue: inputQueue,
                sessionLabel: String(generation.uuidString.prefix(8)),
                relayState: relayDiagnostics,
                onAudioHealth: { [weak self] warning in
                    Task { @MainActor [weak self] in
                        guard let self, self.streamGeneration == generation else { return }
                        self.audioWarning = warning
#if !os(visionOS)
                        self.audioDiagnosticText = warning ?? "Audio resuming…"
#endif
                    }
                },
                onAudioProgress: onAudioProgress,
                shouldReportProgress: shouldReportProgress,
                liveBitrate: sessionBitrate,
                beforeTransportClose: closePhysicalCapture
            ) { [weak self] frame in
                if frameMailbox.offer(frame) {
                    Task { @MainActor [weak self] in
                        guard let self, let newest = frameMailbox.takeNewest(),
                              self.streamGeneration == generation else { return }
                        self.latestFrame = newest
                        let dimensions = PlankFrameDimensions(
                            width: newest.width, height: newest.height
                        )
                        let changed = self.frameDimensions != dimensions
                        if changed {
                            self.frameDimensions = dimensions
#if PLANK_TABLET_RELAY
                            sessionTabletBridge.updateCanvas(width: dimensions.width, height: dimensions.height)
#endif
                        }
                        self.videoSurfaces.frame(newest)
                        if case .streaming = self.phase {
                            guard changed else { return }
                        } else {
                            self.phase = .streaming(identity, activeAuthentication, newest.frameNumber)
                        }
#if PLANK_PENCIL_RELAY_RECEIVER
                        self.pencilRelay.sync()
#endif
                    }
                }
            } onVideoProgress: { [weak self] progress in
                Task { @MainActor [weak self] in
                    guard let self, self.streamGeneration == generation else { return }
#if os(visionOS)
                    if self.toolbarMetrics.readings != progress {
                        self.toolbarMetrics.readings = progress
                    }
#else
                    guard self.videoDiagnosticsEnabled else { return }
                    self.videoDiagnosticText = progress.summary
#endif
                }
            } onCursor: { [weak self] update in
                if cursorMailbox.offer(update) {
                    Task { @MainActor [weak self] in
                        let updates = cursorMailbox.takeNewest()
                        guard let self, self.streamGeneration == generation else { return }
                        for update in updates {
                            switch update {
                            case let .position(cursor):
                                self.remoteCursor = cursor
#if PLANK_TABLET_RELAY
                                sessionTabletBridge.cursor(x: Int(cursor.x), y: Int(cursor.y))
#endif
                                self.videoSurfaces.cursor(cursor)
                            case let .shape(shape):
                                self.remoteCursorShape = shape
                                self.videoSurfaces.shape(shape)
                            }
                        }
                    }
                }
            } onHostFeatures: { [weak self] flags in
#if PLANK_TABLET_RELAY
                preflight.observeHostFeatures(
                    rawHid: flags & PlankHostFeature.rawHidTablet != 0,
                    focusSuspend: flags & PlankHostFeature.rawHidFocusSuspend != 0
                )
#if PLANK_NATIVE_MAC_WACOM
                if (localSource.usesRegisteredRelay && startRelay) || usbMask != 0 {
                    sessionTabletBridge.startIfPaired(hostFeatures: flags, tablet: localSource.usesRegisteredRelay && startRelay)
                }
#else
                if startRelay || usbMask != 0 {
                    sessionTabletBridge.startIfPaired(hostFeatures: flags, tablet: startRelay)
                }
#endif
#endif
                Task { @MainActor [weak self] in
                    guard let self, self.streamGeneration == generation else { return }
                    self.hostSupportsNormalizedPen = flags & PlankHostFeature.normalizedPen != 0
#if PLANK_PENCIL_RELAY_RECEIVER
                    self.pencilRelay.sync()
#endif
                    self.tabletHostFeatures = flags
#if PLANK_NATIVE_MAC_WACOM
                    localWacom?.hostFeatures(flags, active: self.tabletSceneActive)
#endif
                    if !self.hostSupportsTabletRelay {
                        let status = "This Host does not support Wacom Relay; continuing without it."
                        if self.waitingForTablet {
                            self.continueWithoutTablet(status: status)
                        } else {
                            self.tabletRelayStatus = status
                        }
                    } else if self.waitingForTablet {
                        self.scheduleTabletAvailabilityGrace(generation: generation)
                    }
                }
            } onRawHid: { frame in
#if PLANK_TABLET_RELAY
                preflight.observeHostFrame(frame)
#if PLANK_NATIVE_MAC_WACOM
                if let localWacom { localWacom.control(frame) }
                else if localSource.usesRegisteredRelay { sessionTabletBridge.forwardHostFrame(frame) }
#else
                sessionTabletBridge.forwardHostFrame(frame)
#endif
#endif
            } onTabletFrameSent: { frame in
#if PLANK_TABLET_RELAY
                preflight.observeSentTabletFrame(frame)
#if PLANK_NATIVE_MAC_WACOM
                localWacom?.observeSent(frame)
#endif
#endif
            }
        } catch {
            guard !Task.isCancelled, streamGeneration == generation else { return }
            // Invalidate queued frame, cursor and Relay callbacks before showing
            // retry controls. A late frame must never revive a failed session.
            streamGeneration = UUID()
            if error is PlankTakeoverFailure { lastAuthentication = nil }
            if case PlankHTTPError.signInRequired = error { lastAuthentication = nil }
            if case PlankHTTPError.rejected(401, _) = error { lastAuthentication = nil }
            inputQueue.stop()
#if PLANK_PENCIL_RELAY_RECEIVER
            pencilRelay.endDesktop()
#endif
#if PLANK_TABLET_RELAY
            sessionTabletBridge.close(reason: .upstreamSessionFailure)
            tabletRelayStatus = "Tablet link idle; start a desktop session to connect."
            applyRelayLink(.sessionEnded)
            tabletPreflightSummary = "No active Wacom preflight."
            tabletTimeoutNotice = nil
            waitingForTablet = false
            showingTabletWaitScreen = false
            tabletWaitTimeoutID = UUID()
#endif
            hostSupportsNormalizedPen = false
            tabletHostFeatures = 0
            clearPresentation()
            let now = ContinuousClock.now
            if case PlankSessionError.desktopHandoff = error {
                guard case .streaming(_, let active, _) = phase, recovery.active,
                      let greeter, let budget = transitionCredentials?.budget, budget.canRetry(at: now) else {
                    endRecovery(error)
                    return
                }
                phase = .startingSession(identity, active)
                continueLinuxSignIn(after: greeter, budget: budget, client: httpClient,
                                    host: connectedHost, identity: identity)
                return
            }
            transitionCredentials = nil
            if case PlankSessionError.sessionTakenOver = error {
                endRecovery(error)
                return
            }
            if case .streaming(let identity, let active, _) = phase,
               case PlankSessionError.lostTransport = error, recovery.lost(now: now) {
                phase = .startingSession(identity, active)
                NSLog("PLANK recovery: transport interrupted, waiting for workstation")
                waitForWorkstation()
                return
            }
            if recovery.issued || httpClient.macHost { lastAuthentication = nil }
            if case PlankSessionError.lostTransport = error, lastAuthentication == nil {
                endRecovery(PlankHTTPError.signInRequired)
                return
            }
            cancelRecovery()
            phase = .failed(Self.message(for: error))
        }
    }

    private func prepareStream(
        client httpClient: PlankHTTPClient, authentication: PlankAuthentication, host connectedHost: HostBookmark,
        presentation: PlankDesktopPresentation, localDisplayLayout: PlankLocalDisplayLayout?, mtu udpPayloadMTU: UInt32,
        confirmTakeover: PlankConfirmTakeover?
    ) async throws -> (PlankAuthentication, PlankTopology, PlankLaunchCredentials) {
        if let problem = connectedHost.videoProblem(mac: httpClient.macHost) {
            throw PlankHTTPError.invalidResponse(problem)
        }
        if httpClient.macHost {
            let generation = streamGeneration
            defer {
                if streamGeneration == generation && preparingMacDisplay { preparingMacDisplay = false }
            }
            let (topology, credentials) = try await httpClient.launchMac(
                connectedHost, mtu: udpPayloadMTU, confirmTakeover: confirmTakeover, onDisplayWait: { [weak self] in
                    guard let self, !Task.isCancelled, self.streamGeneration == generation else { return }
                    self.preparingMacDisplay = true
                })
            return (authentication, topology, credentials)
        }
        let (readyAuthentication, hostTopology, applications) =
            try await loadSessionMetadata(
                httpClient: httpClient,
                authentication: authentication
            )
        try Task.checkCancellation()
        guard let desktop = applications.first(where: {
            $0.title.localizedCaseInsensitiveCompare("Desktop") == .orderedSame
        }) ?? applications.first else {
            throw PlankHTTPError.invalidResponse("The Host has no Desktop application.")
        }
        let requestedTopology = hostTopology.requesting(connectedHost.spatialDisplaySize,
            second: connectedHost.secondDisplaySize, primaryOutput: localDisplayLayout?.primarySpatialIndex)
        if let localDisplayLayout, connectedHost.secondDisplaySize != nil {
            NSLog("PLANK display request: localPrimarySide=%@ negotiatedPrimarySide=%@ modes=%@",
                localDisplayLayout.primarySpatialIndex.map(String.init) ?? "unmapped",
                requestedTopology.requestedPrimaryOutput.map(String.init) ?? "not supported",
                requestedTopology.layout.virtualModes.joined(separator: ","))
        }
        return try await launchDesktop(
            httpClient: httpClient,
            authentication: readyAuthentication,
            connectedHost: connectedHost,
            applicationID: desktop.id,
            requestedTopology: requestedTopology,
            presentation: presentation,
            udpPayloadMTU: udpPayloadMTU,
            // Read once per connection: a change applies to the next one.
            playAudioOnHost: PlankAudioPreferences.playOnHost(),
            confirmTakeover: confirmTakeover
        )
    }

    private func loadSessionMetadata(
        httpClient: PlankHTTPClient,
        authentication: PlankAuthentication
    ) async throws -> (PlankAuthentication, PlankTopology, [PlankApplication]) {
        func load() async throws -> (PlankTopology, [PlankApplication]) {
            async let topology = httpClient.fetchTopology()
            async let applications = httpClient.fetchApplications()
            return try await (topology, applications)
        }

        guard httpClient.sessionToken != nil else { throw PlankHTTPError.signInRequired }
        do {
            let (topology, applications) = try await load()
            return (authentication, topology, applications)
        } catch let PlankHTTPError.rejected(code, _) where code == 401 {
            let renewed = try await renewForTransition(httpClient, deadline:
                PlankSessionStartupDeadline(now: .now, waitingForRelease: false))
            let (topology, applications) = try await load()
            return (renewed, topology, applications)
        }
    }

    private func renewForTransition(_ client: PlankHTTPClient, for step: PlankStartupSignIn.Renewal = .displaySetup,
                                    deadline: PlankSessionStartupDeadline) async throws -> PlankAuthentication {
        guard client === httpClient else { throw CancellationError() }
        let credentials = try PlankStartupSignIn.claim(&transitionCredentials, for: step, at: .now)
        lastAuthentication = nil
        let budget = deadline.deadline < credentials.budget.deadline ? deadline : credentials.budget
        let authentication = try await budget.bounded {
            try await client.refreshAuthentication(username: credentials.username,
                                                   password: credentials.password)
        }
        try Task.checkCancellation()
        guard client === httpClient else { throw CancellationError() }
        lastAuthentication = authentication
        return authentication
    }

    // A greeter's wake ticket dies with it. Complete this one in-progress
    // login only after the pinned Host proves a different worker is ready.
    private func continueLinuxSignIn(after greeter: PlankLinuxGreeter, budget: PlankSessionStartupDeadline,
                                     client: PlankHTTPClient, host: HostBookmark, identity: PlankHostIdentity) {
        let generation = streamGeneration
        openingDesktop = true
        recovery = PlankSessionRecovery()
        reconnectTask = Task { [weak self] in
            do {
                try await budget.waitForReplacement { try await client.desktopWorkerReady(after: greeter) }
                guard let self, !Task.isCancelled, streamGeneration == generation,
                      client === httpClient, matchesDestination(host) else { return }
                guard recovery.active else { throw PlankHTTPError.signInRequired }
                let authentication = try await renewForTransition(client, for: .desktopHandoff, deadline: budget)
                guard !Task.isCancelled, generation == streamGeneration, client === httpClient else { return }
                guard recovery.active, authentication.desktopStage == "user", budget.canRetry(at: .now) else {
                    throw PlankHTTPError.signInRequired
                }
                reconnectTask = nil
                reopenDesktop(host, identity: identity, authentication: authentication)
            } catch {
                guard let self, !Task.isCancelled, generation == streamGeneration, client === httpClient else { return }
                if case PlankHTTPError.signInRequired = error {
                    endRecovery(PlankSessionError.desktopHandoff)
                } else if error is PlankSessionStartupDeadline.Expired {
                    endRecovery(PlankSessionError.desktopHandoff)
                } else {
                    endRecovery(error)
                }
            }
        }
    }

    private func launchDesktop(
        httpClient client: PlankHTTPClient,
        authentication initialAuthentication: PlankAuthentication,
        connectedHost host: HostBookmark,
        applicationID: Int,
        requestedTopology: PlankTopology,
        presentation: PlankDesktopPresentation,
        udpPayloadMTU: UInt32,
        playAudioOnHost: Bool,
        confirmTakeover: PlankConfirmTakeover?
    ) async throws -> (PlankAuthentication, PlankTopology, PlankLaunchCredentials) {
        @Sendable func launch(_ topology: PlankTopology,
                              confirming: PlankConfirmTakeover? = nil) async throws -> PlankLaunchCredentials {
            try await client.launchDesktop(
                topology: topology, applicationID: applicationID, frameRate: host.streamFrameRate,
                presentation: presentation, udpPayloadMTU: udpPayloadMTU, playAudioOnHost: playAudioOnHost,
                video: host.videoSelection(mac: false), confirmTakeover: confirming
            )
        }
        try Task.checkCancellation()
        let firstStatus: Int
        do {
            return (initialAuthentication, requestedTopology,
                    try await launch(requestedTopology, confirming: confirmTakeover))
        } catch let PlankHTTPError.rejected(code, _) where PlankSessionStartupDeadline.handles(code) {
            firstStatus = code
        }

        var authentication = initialAuthentication
        return try await PlankSessionStartupDeadline.resume(after: firstStatus) { deadline in
            authentication = try await renewForTransition(client, deadline: deadline)
        } attempt: { deadline in
            let topology = try await deadline.bounded { try await client.fetchTopology() }
            guard topology.matches(host.spatialDisplaySize, second: host.secondDisplaySize,
                                   primaryOutput: requestedTopology.requestedPrimaryOutput) else { return nil }
            let request = topology.requesting(host.spatialDisplaySize, second: host.secondDisplaySize,
                                              primaryOutput: requestedTopology.requestedPrimaryOutput)
            let credentials = try await deadline.bounded { try await launch(request) }
            return (authentication, request, credentials)
        }
    }

    // Presentation failure belongs to the registered surface only. Ignore a
    // Metal completion from a view that has already been replaced.
    func presentationFailed(surface: UUID, message: String) {
        guard videoSurfaces.contains(surface), hasActiveDesktopSession, !isClosingSession else { return }
        disconnectSession()
        phase = .failed(message)
    }

    // The window owns these callbacks. Replacing the video view during
    // recovery is not a request to disconnect or open another window.
    func desktopActivity(active: Bool, background: Bool) {
        guard hasActiveDesktopSession else { return }
        if !active {
            if background {
                transitionCredentials = nil
                if openingDesktop {
                    endRecovery(PlankSessionError.desktopHandoff)
                    return
                }
            }
            recovery.away(background: background, now: .now)
            return
        }
        if recovery.foreground(now: .now) {
            NSLog("PLANK recovery: requesting a fresh picture")
            inputQueue.requestPicture()
        }
        if recovery.waiting { resumeWhenReady() }
    }

    private func waitForWorkstation() {
        reconnectExpiry?.cancel()
        guard let deadline = recovery.deadline else { return }
        let generation = streamGeneration
        reconnectExpiry = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard let self, generation == streamGeneration, waitingForWorkstation else { return }
            endRecovery(PlankHTTPError.signInRequired)
        }
        resumeWhenReady()
    }

    private func resumeWhenReady() {
        guard recovery.active, reconnectTask == nil, let deadline = recovery.deadline,
              let host = connectedHost, let client = httpClient, let identity = lastIdentity else { return }
        if recovery.setupReady {
            guard let authentication = recovery.launchWhenActive(now: .now) else {
                endRecovery(PlankHTTPError.signInRequired)
                return
            }
            NSLog("PLANK recovery: verified the previous session, reopening the desktop")
            reopenDesktop(host, identity: identity, authentication: authentication)
            return
        }
        guard let grant = recovery.take(now: .now) else {
            endRecovery(PlankHTTPError.signInRequired)
            return
        }
        let generation = streamGeneration
        reconnectTask = Task { [weak self] in
            do {
                var requestedAt = ContinuousClock.now
                let authentication = try await PlankSessionRecovery.exchange(until: deadline) { [weak self] in
                    guard let self, streamGeneration == generation else { throw CancellationError() }
                    guard recovery.active else { return nil }
                    requestedAt = .now
                    return try await client.redeem(grant)
                }
                guard let self, !Task.isCancelled, client === httpClient, streamGeneration == generation,
                      matchesDestination(host) else { return }
                reconnectTask = nil
                recovery.redeemed(authentication, requestedAt: requestedAt)
                waitForWorkstation()
            } catch {
                guard let self, !Task.isCancelled, streamGeneration == generation, client === httpClient else { return }
                endRecovery(error)
            }
        }
    }

    private func reopenDesktop(_ host: HostBookmark, identity: PlankHostIdentity, authentication: PlankAuthentication) {
        lastAuthentication = authentication
        phase = .authenticated(identity, authentication)
        startSession(displaySize: host.spatialDisplaySize, frameRate: host.streamFrameRate,
                     videoBitrateKbps: host.videoBitrateKbps, secondDisplaySize: host.secondDisplaySize,
                     presentation: resumePresentation, localDisplayLayout: resumeLayout)
    }

    private func endRecovery(_ error: Error) {
        let message: String
        if case PlankHTTPError.signInRequired = error {
            message = recovery.signInMessage(now: .now)
        } else {
            message = Self.message(for: error)
        }
        clearSignIn()
        phase = .failed(message)
    }

    private func cancelRecovery() {
        openingDesktop = false
        preparingMacDisplay = false
        reconnectExpiry?.cancel()
        reconnectExpiry = nil
        reconnectTask?.cancel()
        reconnectTask = nil
        recovery = PlankSessionRecovery()
    }

    func disconnectSession() {
        guard !isClosingSession else { return }
        // Disconnect is an explicit end, including on older Hosts that
        // never issued a wake ticket. Never offer to reuse a spent login.
        clearSignIn()
#if PLANK_NATIVE_MAC_WACOM
        if let nativeWacom {
            self.nativeWacom = nil
            isClosingSession = true
            Task {
                await nativeWacom.close()
                isClosingSession = false
                disconnectAfterCaptureRelease()
            }
            return
        }
#endif
        disconnectAfterCaptureRelease()
    }

    private func disconnectAfterCaptureRelease() {
        finishDesktop(next: .idle)
    }

    @discardableResult
    private func finishDesktop(next: ConnectionPhase) -> Task<Void, Never>? {
        let taskToStop = streamTask ?? stoppingStreamTask
        taskToStop?.cancel()
        if let taskToStop { stoppingStreamTask = taskToStop }
        streamTask = nil
#if PLANK_TABLET_RELAY
        let closingTabletBridge = tabletBridge ?? stoppingTabletBridge
        closingTabletBridge?.close(reason: .userDisconnect)
        stoppingTabletBridge = closingTabletBridge
        tabletBridge = nil
        tabletSceneActive = false
        usbInputStatus = .paused
        tabletRelayStatus = "Tablet link idle; start a desktop session to connect."
        applyRelayLink(.sessionEnded)
        tabletPreflightSummary = "No active Wacom preflight."
        tabletInputPolicy.begin(hasPairedTablet: false)
        checkingTabletAgain = false
        tabletTimeoutNotice = nil
        waitingForTablet = false
        showingTabletWaitScreen = false
        tabletWaitTimeoutID = UUID()
#endif
        hostSupportsNormalizedPen = false
        tabletHostFeatures = 0
        streamGeneration = UUID()
        let closingGeneration = streamGeneration
#if PLANK_PENCIL_RELAY_RECEIVER
        pencilRelay.endDesktop()
#endif
        inputQueue.stop()
        clearPresentation()
        phase = next
        return awaitStreamClosure(taskToStop, generation: closingGeneration)
    }

    private func resetStatistics() {
        audioWarning = nil
        activeVideo = nil
        activePayload = nil
        activeRoute = nil
        toolbarMetrics.readings = PlankToolbarReadings()
#if !os(visionOS)
        videoDiagnosticText = "Video starting…"
        audioDiagnosticText = "Audio starting…"
#endif
    }

    private func clearPresentation() {
        resetStatistics()
        latestFrame = nil
        remoteCursor = nil
        remoteCursorShape = nil
        frameDimensions = nil
        sessionTopology = nil
        sessionLocalDisplayLayout = nil
        liveBitrateController = nil
        liveBitrate = nil
        videoSurfaces.frame(nil)
        videoSurfaces.cursor(nil)
        videoSurfaces.shape(nil)
    }

    @discardableResult
    private func awaitStreamClosure(_ task: Task<Void, Never>?, generation: UUID) -> Task<Void, Never>? {
#if PLANK_TABLET_RELAY
        let closingBridge = stoppingTabletBridge
        isClosingSession = task != nil || closingBridge != nil
        guard task != nil || closingBridge != nil else { return nil }
#else
        isClosingSession = task != nil
        guard task != nil else { return nil }
#endif
        return Task { [weak self] in
            // Closing the window never makes the Host session reusable. Wait
            // until the worker and Relay link have both released their sessions.
            await task?.value
#if PLANK_TABLET_RELAY
            await closingBridge?.waitForClose()
#endif
            guard let self, self.streamGeneration == generation else { return }
            self.stoppingStreamTask = nil
#if PLANK_TABLET_RELAY
            if self.stoppingTabletBridge === closingBridge {
                self.stoppingTabletBridge = nil
            }
#endif
            self.isClosingSession = false
        }
    }

    // Input handoff can anchor the mouse at the pen's latest Host position
    // without publishing cursor updates through SwiftUI.
    func currentPointerPosition() -> (x: Int, y: Int)? {
        guard let remoteCursor else { return nil }
        return (Int(remoteCursor.x), Int(remoteCursor.y))
    }

#if PLANK_NATIVE_MAC_WACOM
    var nativeMouseOwnsPointer: Bool { inputQueue.nativeMouseOwnsPointer }
#endif

    func movePointer(x: Int, y: Int, width: Int, height: Int) {
#if PLANK_PENCIL_RELAY_RECEIVER
        guard !pencilRelay.strokeActive else { return }
#endif
#if PLANK_TABLET_RELAY
        guard !waitingForTablet else { return }
#endif
        guard width > 1, height > 1 else { return }
        let maximumX = min(width - 1, Int(UInt16.max))
        let maximumY = min(height - 1, Int(UInt16.max))
        inputQueue.append(.pointer(
            x: UInt16(clamping: x),
            y: UInt16(clamping: y),
            maximumX: UInt16(maximumX),
            maximumY: UInt16(maximumY)
        ))
    }

    var acceptsNormalizedPen: Bool {
        guard hostSupportsNormalizedPen else { return false }
#if PLANK_PENCIL_RELAY_RECEIVER
        guard !pencilRelay.ownsPen else { return false }
#endif
#if PLANK_TABLET_RELAY
        // A selected raw Relay owns the Host tablet backend. Never alternate
        // that backend with normalized Pencil reports.
#if PLANK_NATIVE_MAC_WACOM
        guard sessionNativeSource == .off else { return false }
#else
        guard PlankRelayKeys.relayRegistry().selection == .off else { return false }
#endif
#endif
        return true
    }

    func sendPen(_ pen: PlankNormalizedPen) {
        guard acceptsNormalizedPen else { return }
        inputQueue.append(.pen(pen))
    }

    func setMouseButton(number: UInt8, pressed: Bool) {
#if PLANK_PENCIL_RELAY_RECEIVER
        guard !pressed || !pencilRelay.strokeActive else { return }
#endif
#if PLANK_TABLET_RELAY
        guard tabletInputPolicy.allowsMouseButton(number, pressed: pressed) else { return }
#endif
        inputQueue.append(.button(number: number, pressed: pressed))
    }

    func scroll(vertical: Int16, horizontal: Int16 = 0) {
#if PLANK_PENCIL_RELAY_RECEIVER
        guard !pencilRelay.strokeActive else { return }
#endif
#if PLANK_TABLET_RELAY
        guard !waitingForTablet else { return }
#endif
        guard vertical != 0 || horizontal != 0 else { return }
        inputQueue.append(.scroll(vertical: vertical, horizontal: horizontal))
    }

    func sendText(_ text: String) {
#if PLANK_TABLET_RELAY
        guard !waitingForTablet else { return }
#endif
        guard let data = text.data(using: .utf8), !data.isEmpty else { return }
        inputQueue.append(.text(data))
    }

    // Transport-neutral atomic sink for direct iPad controls. The action
    // ledger is committed by its owner only if this complete batch is admitted.
    func offerControlKeys(_ batch: [PlankControlKeyEvent]) -> Bool {
#if PLANK_TABLET_RELAY
        var policy = tabletInputPolicy
        guard batch.allSatisfy({ policy.allowsKey($0.code,pressed:$0.pressed,modifiers:$0.modifiers) }) else { return false }
#endif
        guard inputQueue.offerControlKeys(batch) else { return false }
#if PLANK_TABLET_RELAY
        tabletInputPolicy = policy
#endif
        return true
    }

    func pressKey(code: UInt16, modifiers: UInt8 = 0) {
        sendKey(code: code, pressed: true, modifiers: modifiers)
        sendKey(code: code, pressed: false, modifiers: modifiers)
    }

    func sendKey(code: UInt16, pressed: Bool, modifiers: UInt8) {
#if PLANK_TABLET_RELAY
        guard tabletInputPolicy.allowsKey(code, pressed: pressed, modifiers: modifiers) else { return }
#endif
#if PLANK_PENCIL_RELAY_RECEIVER
        guard let event = pencilKeyOwnership.update(code:code,pressed:pressed,modifiers:modifiers,source:.local) else { return }
        inputQueue.append(.key(code:event.code,pressed:event.pressed,modifiers:event.modifiers))
#else
        inputQueue.append(.key(code: code, pressed: pressed, modifiers: modifiers))
#endif
    }

    // Deliver just this credential submission's success. Phase also becomes
    // authenticated during a wake or retry, which must never open a window.
    func signInAndStart(username: String, password: String, for host: HostBookmark,
                        store: HostStore, presentation: PlankDesktopPresentation = .combinedWindow,
                        localDisplayLayout: PlankLocalDisplayLayout? = nil,
                        stillSelected: @MainActor () -> Bool,
                        didStart: @MainActor () -> Void = {}) async {
        guard stillSelected(), case .needsCredentials = phase, matchesDestination(host),
              !username.isEmpty, !password.isEmpty else { return }
        guard let httpClient,
              let identity = lastIdentity else {
            phase = .failed("The workstation connection is no longer ready.")
            return
        }

        phase = .authenticating(identity)
        do {
            let authentication = try await httpClient.authenticate(
                username: username,
                password: password
            )
            guard self.httpClient === httpClient else { return }
            if !httpClient.macHost {
                transitionCredentials = PlankStartupSignIn(username: username, password: password,
                    budget: PlankSessionStartupDeadline(now: .now, waitingForRelease: false))
            }
            lastAuthentication = authentication
            phase = .authenticated(identity, authentication)
            if stillSelected(), let current = store.hosts.first(where: { host.sameDestination(as: $0) }),
               current.video == connectedHost?.video {
                startSession(displaySize: current.spatialDisplaySize, frameRate: current.streamFrameRate,
                             videoBitrateKbps: current.videoBitrateKbps, secondDisplaySize: current.secondDisplaySize,
                             presentation: presentation, localDisplayLayout: localDisplayLayout,
                             interactiveSignIn: true)
            }
            if hasActiveDesktopSession {
                store.markConnected(host)
                didStart()
            } else {
                clearSignIn()
                if case .authenticated = phase { phase = .idle }
            }
        } catch {
            guard self.httpClient === httpClient else { return }
            transitionCredentials = nil
            lastAuthentication = nil
            phase = .failed(Self.message(for: error))
        }
    }

    func requiresSessionCloseForBookmark(_ edited: HostBookmark) -> Bool {
        PlankBookmarkSessionPolicy.requiresClosure(
            edited: edited, connected: connectedHost,
            authenticated: httpClient != nil && lastAuthentication != nil
        )
    }

    func closeSessionForBookmarkChange(_ edited: HostBookmark) async {
        guard requiresSessionCloseForBookmark(edited) else { return }
        NSLog("PLANK session: closing authenticated connection for bookmark change")
        // reset clears HTTP/session credentials immediately and invalidates old
        // callbacks. Save cannot complete until both stream and Relay have ended.
        let closure = reset()
        await closure?.value
        NSLog("PLANK session: bookmark teardown complete; fresh sign-in required")
    }

    @discardableResult
    func reset() -> Task<Void, Never>? {
#if PLANK_NATIVE_MAC_WACOM
        if let nativeWacom {
            self.nativeWacom = nil
            isClosingSession = true
            return Task {
                await nativeWacom.close()
                isClosingSession = false
                await resetAfterCaptureRelease()?.value
            }
        }
#endif
        return resetAfterCaptureRelease()
    }

    private func resetAfterCaptureRelease() -> Task<Void, Never>? {
        clearSignIn()
        connectedHost = nil
        activeHostID = nil
        return finishDesktop(next: .idle)
    }

    func registerVideoSurface(
        id: UUID,
        frame: @escaping (PlankRenderedFrame?) -> Void,
        cursor: @escaping (PlankRemoteCursor?) -> Void,
        cursorShape: @escaping (PlankRemoteCursorShape?) -> Void
    ) {
        videoSurfaces.register(id: id, surface: .init(frame: frame, cursor: cursor, shape: cursorShape))
        frame(latestFrame)
        cursor(remoteCursor)
        cursorShape(remoteCursorShape)
    }

    func unregisterVideoSurface(id: UUID) {
        videoSurfaces.unregister(id: id)
    }

    private static func message(for error: Error) -> String {
        if let error = error as? LocalizedError,
           let description = error.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
