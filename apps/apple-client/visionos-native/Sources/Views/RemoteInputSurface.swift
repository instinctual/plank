import GameController
import SwiftUI
import UIKit

@MainActor
final class RemoteInputController: UIViewController {
    var didAttach: (() -> Void)?
    private var lockRequested = false
    private var requestLogBudget = 4
    override var prefersPointerLocked: Bool { lockRequested }

    override func loadView() {
        let input = AttachedInputView()
        input.didAttach = { [weak self] in self?.didAttach?() }
        view = input
    }
    func updatePointerLockRequest(_ requested: Bool) {
        guard lockRequested != requested else { return }
        lockRequested = requested
        NSLog("PLANK mouse capture preference: %d", requested ? 1 : 0)
        var controller: UIViewController? = self
        var chain: [String] = []
        while let current = controller {
            current.setNeedsUpdateOfPrefersPointerLocked()
            if requested && requestLogBudget > 0 {
                chain.append("\(type(of: current)):prefers=\(current.prefersPointerLocked),child=\(current.childViewControllerForPointerLock != nil)")
            }
            controller = current.parent
        }
        if !chain.isEmpty {
            requestLogBudget -= 1
            NSLog("PLANK mouse capture controller chain: %@", chain.joined(separator: " -> "))
        }
    }
    private final class AttachedInputView: UIView {
        var didAttach: (() -> Void)?
        override func didMoveToWindow() { super.didMoveToWindow(); didAttach?() }
    }
}

struct RemoteInputSurface: UIViewControllerRepresentable {
    let releaseGeneration: Int
    let trackingGeneration: Int
    let controlsPresented: Bool
    let toolbarFocusGeneration: Int
    let mouseSensitivity: Double
    @ObservedObject var controlWindows: PlankSessionControlWindows
    let sceneInBackground: Bool
    let sceneIsActive: Bool
    @ObservedObject var mouseCapture: PlankMouseCaptureRequest
    let frameDimensions: PlankFrameDimensions
    let pointerPosition: @MainActor () -> (x: Int, y: Int)?
    let onPointer: @MainActor (CGPoint) -> Void
    let onButton: @MainActor (UInt8, Bool) -> Void
    let onScroll: @MainActor (Int16, Int16) -> Void
    let onWindowFocus: @MainActor (PlankSessionFocus.Effects) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onPointer: onPointer,
            onButton: onButton,
            onScroll: onScroll,
            onWindowFocus: onWindowFocus
        )
    }

    func makeUIViewController(context: Context) -> RemoteInputController {
        let controller = RemoteInputController()
        let view = controller.view!
        context.coordinator.inputController = controller
        controller.didAttach = { [weak coordinator = context.coordinator] in
            coordinator?.observePointerLock()
        }
        context.coordinator.mouseSensitivity = PlankMouseSensitivity.normalized(mouseSensitivity)
        context.coordinator.mouseCapture = mouseCapture
        context.coordinator.frameDimensions = frameDimensions
        context.coordinator.pointerPosition = pointerPosition
        view.backgroundColor = .clear
        view.isOpaque = false

        let hover = UIHoverGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleHover(_:))
        )
        hover.delegate = context.coordinator
        view.addGestureRecognizer(hover)
        view.addInteraction(UIPointerInteraction(delegate: context.coordinator))

        let mousePress = PhysicalMousePressRecognizer()
        mousePress.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        mousePress.cancelsTouchesInView = false
        mousePress.delegate = context.coordinator
        mousePress.onPointer = { [weak coordinator = context.coordinator] location in
            coordinator?.absolutePointer(location)
        }
        mousePress.onButton = { [weak coordinator = context.coordinator] button, pressed in
            coordinator?.absoluteButton(button, pressed)
        }
        view.addGestureRecognizer(mousePress)
        context.coordinator.inputView = view
        context.coordinator.controlsPresented = controlsPresented
        context.coordinator.toolbarFocusGeneration = toolbarFocusGeneration
        context.coordinator.controlWindows = controlWindows
        context.coordinator.sceneInBackground = sceneInBackground
        context.coordinator.sceneIsActive = sceneIsActive
        context.coordinator.beginMouseMotionTracking()

        let wheel = WheelCaptureScrollView(frame: .zero)
        wheel.backgroundColor = .clear
        wheel.isOpaque = false
        wheel.showsVerticalScrollIndicator = false
        wheel.showsHorizontalScrollIndicator = false
        wheel.contentInsetAdjustmentBehavior = .never
        wheel.bounces = false
        wheel.panGestureRecognizer.allowedTouchTypes = []
        wheel.panGestureRecognizer.allowedScrollTypesMask = .discrete
        wheel.delegate = context.coordinator
        wheel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(wheel)
        NSLayoutConstraint.activate([
            wheel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wheel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            wheel.topAnchor.constraint(equalTo: view.topAnchor),
            wheel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        return controller
    }

    func updateUIViewController(_ controller: RemoteInputController, context: Context) {
        let view = controller.view!
        context.coordinator.mouseSensitivity = PlankMouseSensitivity.normalized(mouseSensitivity)
        context.coordinator.mouseCapture = mouseCapture
        context.coordinator.frameDimensions = frameDimensions
        context.coordinator.pointerPosition = pointerPosition
        context.coordinator.onPointer = onPointer
        context.coordinator.onButton = onButton
        context.coordinator.onScroll = onScroll
        context.coordinator.onWindowFocus = onWindowFocus
        context.coordinator.controlWindows = controlWindows
        context.coordinator.sceneInBackground = sceneInBackground
        context.coordinator.sceneIsActive = sceneIsActive
        // Register/deregister of an ornament window is a focus event too.
        context.coordinator.scheduleFocusEvaluation()
        if context.coordinator.controlsPresented != controlsPresented {
            let controlsClosed = !controlsPresented
            context.coordinator.controlsPresented = controlsPresented
            if controlsClosed { context.coordinator.returnFocusFromControls() }
            context.coordinator.scheduleFocusEvaluation()
            for interaction in view.interactions {
                (interaction as? UIPointerInteraction)?.invalidate()
            }
        }
        if context.coordinator.toolbarFocusGeneration != toolbarFocusGeneration {
            context.coordinator.toolbarFocusGeneration = toolbarFocusGeneration
            if !controlsPresented { context.coordinator.returnFocusFromControls() }
        }
        if context.coordinator.trackingGeneration != trackingGeneration {
            context.coordinator.trackingGeneration = trackingGeneration
            context.coordinator.refreshMouseMotionTracking()
        }
        if context.coordinator.releaseGeneration != releaseGeneration {
            context.coordinator.releaseGeneration = releaseGeneration
            context.coordinator.releaseButtons()
            for recognizer in view.gestureRecognizers ?? [] {
                (recognizer as? PhysicalMousePressRecognizer)?.releaseIfNeeded()
            }
        }
        context.coordinator.updateCaptureRequest()
    }

    static func dismantleUIViewController(_ controller: RemoteInputController, coordinator: Coordinator) {
        controller.updatePointerLockRequest(false)
        let view = controller.view!
        coordinator.stopMouseMotionTracking()
        for recognizer in view.gestureRecognizers ?? [] {
            (recognizer as? PhysicalMousePressRecognizer)?.releaseIfNeeded()
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate, UIScrollViewDelegate, UIPointerInteractionDelegate {
        var onPointer: @MainActor (CGPoint) -> Void
        var onButton: @MainActor (UInt8, Bool) -> Void
        var onScroll: @MainActor (Int16, Int16) -> Void
        var onWindowFocus: @MainActor (PlankSessionFocus.Effects) -> Void
        var releaseGeneration = 0
        var trackingGeneration = 0
        weak var inputView: UIView?
        weak var inputController: RemoteInputController?
        weak var mouseCapture: PlankMouseCaptureRequest?
        var frameDimensions = PlankFrameDimensions(width: 1, height: 1)
        var pointerPosition: (@MainActor () -> (x: Int, y: Int)?)?
        private var capturePolicy = PlankMouseCapturePolicy()
        private var capturedPosition = PlankCapturedMousePosition()
        private var heldButtons = PlankMouseButtons()
        private var pointerLockObserver: NSObjectProtocol?
        private var lastRawMovement = 0.0
        private var lastAbsoluteMovement = 0.0
        private var rawLogAt = 0.0
        private var rawLogBudget = 16
        private var rawCount = 0
        private var absoluteCount = 0
        private var mouseObservers: [NSObjectProtocol] = []
        // GameController provides one set of callbacks per physical mouse.
        // A retiring window must never clear its successor's handlers.
        private static weak var trackingOwner: Coordinator?
        private var trackedMice: [GCMouse] = []
        private var mouseGeneration = 0
        private var sawPhysicalMouseMotion = false
        private var lastPhysicalMouseMotion = 0.0
        var controlsPresented = false
        var toolbarFocusGeneration = 0
        var mouseSensitivity = PlankMouseSensitivity.defaultValue
        weak var controlWindows: PlankSessionControlWindows?
        var sceneInBackground = false
        var sceneIsActive = false
        private var pointerRequestLocation: CGPoint?
        private var pointerRequestLogBudget = 8
        private var focus = PlankSessionFocus.desktop
        private var focusEvaluationScheduled = false
        private var departureCheck: DispatchWorkItem?
        private var focusLogBudget = 200

        init(
            onPointer: @escaping @MainActor (CGPoint) -> Void,
            onButton: @escaping @MainActor (UInt8, Bool) -> Void,
            onScroll: @escaping @MainActor (Int16, Int16) -> Void,
            onWindowFocus: @escaping @MainActor (PlankSessionFocus.Effects) -> Void
        ) {
            self.onPointer = onPointer
            self.onButton = onButton
            self.onScroll = onScroll
            self.onWindowFocus = onWindowFocus
        }

        func beginMouseMotionTracking() {
            if let old = Self.trackingOwner, old !== self { old.stopMouseMotionTracking() }
            Self.trackingOwner = self
            trackMice()
            let center = NotificationCenter.default
            for name in [NSNotification.Name.GCMouseDidConnect, NSNotification.Name.GCMouseDidDisconnect,
                         NSNotification.Name.GCMouseDidBecomeCurrent] {
                mouseObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.trackMice() }
                })
            }
            mouseObservers.append(center.addObserver(
                forName: NSNotification.Name.GCMouseDidStopBeingCurrent, object: nil, queue: .main
            ) { [weak self] note in
                guard let mouse = note.object as? GCMouse else { return }
                let identifier = ObjectIdentifier(mouse)
                MainActor.assumeIsolated {
                    guard let self,
                          let source = self.trackedMice.firstIndex(where: { ObjectIdentifier($0) == identifier }),
                          self.heldButtons.isHolding, self.heldButtons.accepts(source: source + 1) else { return }
                    self.releaseButtons()
                    self.capturedPosition.reset()
                }
            })
            for name in [UIScene.willDeactivateNotification, UIScene.didEnterBackgroundNotification] {
                mouseObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    guard let scene = note.object as? UIWindowScene else { return }
                    MainActor.assumeIsolated {
                        guard let self, scene === self.inputView?.window?.windowScene else { return }
                        self.releaseButtons()
                        self.capturedPosition.reset()
                    }
                })
            }
            // Any key-window change may move focus between the desktop, its
            // own session controls (another window in the same scene) and
            // elsewhere. Evaluate once both halves of a handoff are posted.
            for name in [UIWindow.didBecomeKeyNotification, UIWindow.didResignKeyNotification] {
                mouseObservers.append(center.addObserver(
                    forName: name, object: nil, queue: .main
                ) { [weak self] note in
                    guard let window = note.object as? UIWindow else { return }
                    let resigned = note.name == UIWindow.didResignKeyNotification
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if resigned && window === self.inputView?.window {
                            self.releaseButtons()
                            self.capturedPosition.reset()
                        }
                        self.scheduleFocusEvaluation()
                    }
                })
            }
        }

        func returnFocusFromControls() {
            // Only a deliberate action in this session's controls may reclaim
            // its desktop. Never make the window key on arbitrary raw motion.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.inputView?.window,
                      PlankSessionFocus.shouldReclaimDesktop(
                        controlsPresented: self.controlsPresented,
                        sceneActive: window.windowScene?.activationState == .foregroundActive,
                        background: self.sceneInBackground,
                        desktopIsKey: window.isKeyWindow,
                        ownedControlsAreKey: self.controlWindows?.hasKeyWindow == true) else { return }
                window.makeKey()
                NSLog("PLANK focus: returned desktop key window after closing controls")
                self.scheduleFocusEvaluation()
                self.updateCaptureRequest()
                // The controls used the system pointer style. Refresh only
                // after the desktop is key, so that cached circle is replaced
                // by this canvas's hidden style.
                self.invalidatePointerAppearance()
            }
        }

        private func invalidatePointerAppearance() {
            for interaction in inputView?.interactions ?? [] {
                (interaction as? UIPointerInteraction)?.invalidate()
            }
        }

        func scheduleFocusEvaluation() {
            guard !focusEvaluationScheduled else { return }
            focusEvaluationScheduled = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.focusEvaluationScheduled = false
                    self.evaluateFocus(confirmed: false)
                }
            }
        }

        private func currentFocus() -> (PlankSessionFocus, String) {
            guard let inputWindow = inputView?.window else { return (.away, "no window") }
            if sceneInBackground { return (.away, "background") }
            let keyWindow = inputWindow.windowScene?.windows.first(where: \.isKeyWindow)
            let ownedControlsAreKey = controlWindows?.hasKeyWindow == true
            let observed = PlankSessionFocus.classify(
                desktopWindowIsKey: inputWindow.isKeyWindow,
                sceneHasKeyWindow: keyWindow != nil,
                controlsPresented: controlsPresented,
                registeredControlsAreKey: ownedControlsAreKey
            )
            return (observed, ownedControlsAreKey ? "registered session controls" :
                    keyWindow.map { String(describing: type(of: $0)) } ?? "none")
        }

        private func evaluateFocus(confirmed: Bool) {
            let (observed, keyWindow) = currentFocus()
            if PlankSessionFocus.needsConfirmation(from: focus, to: observed) && !confirmed {
                guard departureCheck == nil else { return }
                let check = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated {
                        self?.departureCheck = nil
                        self?.evaluateFocus(confirmed: true)
                    }
                }
                departureCheck = check
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + PlankSessionFocus.departureConfirmation, execute: check
                )
                return
            }
            departureCheck?.cancel()
            departureCheck = nil
            let previous = focus
            guard observed != previous else { return }
            focus = observed
            if focusLogBudget > 0 {
                focusLogBudget -= 1
                NSLog("PLANK focus: %@ -> %@ (key window %@)",
                      String(describing: previous), String(describing: observed), keyWindow)
            }
            if observed == .desktop { refreshMouseMotionTracking() }
            updateCaptureRequest()
            onWindowFocus(PlankSessionFocus.effects(from: previous, to: observed))
        }

        func refreshMouseMotionTracking() {
            // Do not reinstall an unchanged profile set mid-drag. visionOS
            // exposes several profiles; the one producing input is not always
            // GCMouse.current or the first inventory entry.
            trackMice()
        }

        func stopMouseMotionTracking() {
            releaseButtons()
            if let pointerLockObserver { NotificationCenter.default.removeObserver(pointerLockObserver) }
            pointerLockObserver = nil
            departureCheck?.cancel()
            departureCheck = nil
            mouseGeneration &+= 1
            if Self.trackingOwner === self {
                for mouse in trackedMice { clearRawHandlers(mouse) }
                Self.trackingOwner = nil
            }
            trackedMice.removeAll()
            for observer in mouseObservers {
                NotificationCenter.default.removeObserver(observer)
            }
            mouseObservers.removeAll()
        }

        private func clearRawHandlers(_ mouse: GCMouse) {
            let input = mouse.mouseInput
            input?.mouseMovedHandler = nil
            input?.leftButton.pressedChangedHandler = nil
            input?.rightButton?.pressedChangedHandler = nil
            input?.middleButton?.pressedChangedHandler = nil
            input?.scroll.valueChangedHandler = nil
        }

        private func trackMice() {
            guard Self.trackingOwner === self else { return }
            var discovered = GCMouse.mice()
            if let current = GCMouse.current, !discovered.contains(where: { $0 === current }) {
                discovered.append(current)
            }
            guard Set(discovered.map(ObjectIdentifier.init)) != Set(trackedMice.map(ObjectIdentifier.init)) else {
                updateCaptureRequest()
                return
            }
            releaseButtons()
            capturedPosition.reset()
            for mouse in trackedMice { clearRawHandlers(mouse) }
            trackedMice = discovered
            mouseGeneration &+= 1
            let generation = mouseGeneration
            NSLog("PLANK raw mouse inventory: devices=%d profiles=%d",
                  trackedMice.count, trackedMice.filter { $0.mouseInput != nil }.count)
            for (index, mouse) in trackedMice.enumerated() {
                guard let input = mouse.mouseInput else { continue }
                let source = index + 1
                input.mouseMovedHandler = { [weak self] _, x, y in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.mouseGeneration == generation else { return }
                        self.physicalMovement(x: Double(x), y: Double(y), source: source)
                    }
                }
                let buttons: [(GCControllerButtonInput?, UInt8)] = [
                    (input.leftButton, 1), (input.rightButton, 3), (input.middleButton, 2)
                ]
                for (buttonInput, button) in buttons {
                    buttonInput?.pressedChangedHandler = { [weak self] _, _, pressed in
                        DispatchQueue.main.async { [weak self] in
                            guard let self, self.mouseGeneration == generation else { return }
                            guard self.canForwardRawInput else { self.releaseButtons(); return }
                            guard self.heldButtons.accepts(source: source) else { return }
                            if pressed && !self.heldButtons.isHolding &&
                                (self.capturedPosition.point == nil || CACurrentMediaTime() - self.lastRawMovement > 0.15) {
                                self.anchorFromHost()
                                if let point = self.capturedPosition.point { self.onPointer(point) }
                            }
                            self.forwardButton(button, pressed, source: source)
                        }
                    }
                }
                input.scroll.valueChangedHandler = { [weak self] _, x, y in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.mouseGeneration == generation,
                              self.canForwardRawInput, self.heldButtons.accepts(source: source),
                              x.isFinite, y.isFinite else { return }
                        let vertical = Int16(max(-12, min(12, Double(y).rounded()))) * 120
                        let horizontal = Int16(max(-12, min(12, Double(x).rounded()))) * 120
                        if vertical != 0 || horizontal != 0 { self.onScroll(vertical, horizontal) }
                    }
                }
            }
            updateCaptureRequest()
        }

        private var canForwardRawInput: Bool {
            capturePolicy.usesRawInput && inputView?.window?.isKeyWindow == true &&
                inputView?.window?.windowScene?.activationState == .foregroundActive &&
                !controlsPresented && currentFocus().0 == .desktop
        }

        private var canvasBounds: CGRect {
            guard let view = inputView else { return .zero }
            return PlankDesktopCanvas(dimensions: frameDimensions).rect(in: view.bounds.size)
        }

        private func anchorFromHost() {
            let bounds = canvasBounds
            if let remote = pointerPosition?() {
                capturedPosition.anchor(CGPoint(
                    x: bounds.minX + Double(remote.x) / Double(max(1, frameDimensions.width - 1)) * bounds.width,
                    y: bounds.minY + Double(remote.y) / Double(max(1, frameDimensions.height - 1)) * bounds.height
                ), in: bounds)
            }
        }

        private func physicalMovement(x: Double, y: Double, source: Int) {
            let now = CACurrentMediaTime()
            sawPhysicalMouseMotion = true
            lastPhysicalMouseMotion = now
            rawCount += 1
            // This bounded trace separates lost hover from lost raw input;
            // no pointer coordinates or report payloads are recorded.
            if rawLogBudget > 0 && now - rawLogAt >= 2 {
                rawLogBudget -= 1; rawLogAt = now
                NSLog("PLANK mouse input: raw=%d absolute=%d hoverAgeMs=%.1f requested=%d locked=%d",
                      rawCount, absoluteCount, lastAbsoluteMovement > 0 ? (now - lastAbsoluteMovement) * 1000 : Double(-1),
                      capturePolicy.shouldRequest ? 1 : 0, capturePolicy.systemLocked ? 1 : 0)
                rawCount = 0; absoluteCount = 0
            }
            if canForwardRawInput && heldButtons.accepts(source: source) {
                // After a pen/mouse handoff, start at the Host's newest cursor.
                // Within a mouse burst keep our own position, avoiding delayed
                // Host echoes undoing accumulated movement.
                if !heldButtons.isHolding && (capturedPosition.point == nil || now - lastRawMovement > 0.15) { anchorFromHost() }
                if let point = capturedPosition.move(x: x, y: y, in: canvasBounds, sensitivity: mouseSensitivity) { onPointer(point) }
                lastRawMovement = now
            } else if !canForwardRawInput {
                releaseButtons()
            }
        }

        func absolutePointer(_ location: CGPoint) {
            guard !controlsPresented, !capturePolicy.usesRawInput else { return }
            lastAbsoluteMovement = CACurrentMediaTime()
            absoluteCount += 1
            capturedPosition.anchor(location, in: canvasBounds)
            onPointer(location)
        }

        func absoluteButton(_ button: UInt8, _ pressed: Bool) {
            // UIKit gesture cancellation cannot release a raw-owned drag.
            // Only one path forwards each physical button edge.
            guard !capturePolicy.usesRawInput else { return }
            forwardButton(button, pressed)
        }

        private func forwardButton(_ button: UInt8, _ pressed: Bool, source: Int = 0) {
            if pressed {
                guard !controlsPresented, currentFocus().0 == .desktop else { return }
            }
            guard heldButtons.transition(button, pressed: pressed, source: source) else { return }
            onButton(button, pressed)
        }

        func releaseButtons() {
            for button in heldButtons.releaseAll() { onButton(button, false) }
        }

        func updateCaptureRequest() {
            let wasRaw = capturePolicy.usesRawInput
            capturePolicy.requested = mouseCapture?.requested == true
            capturePolicy.profilesAvailable = trackedMice.contains { $0.mouseInput != nil }
            capturePolicy.desktopFocused = sceneIsActive && currentFocus().0 == .desktop
            capturePolicy.controlsPresented = controlsPresented
            capturePolicy.background = sceneInBackground
            if wasRaw != capturePolicy.usesRawInput {
                rawLogBudget = 16
                rawLogAt = 0
                rawCount = 0
                absoluteCount = 0
                invalidatePointerAppearance()
            }
            if wasRaw && !capturePolicy.usesRawInput {
                releaseButtons()
                capturedPosition.reset()
            }
            // The probe established that raw profiles work in this window
            // without pointer lock. Do not request a lock that the scene denies.
            inputController?.updatePointerLockRequest(false)
            readPointerLock()
        }

        func observePointerLock() {
            if let pointerLockObserver { NotificationCenter.default.removeObserver(pointerLockObserver) }
            pointerLockObserver = nil
            if let state = inputView?.window?.windowScene?.pointerLockState {
                pointerLockObserver = NotificationCenter.default.addObserver(
                    forName: UIPointerLockState.didChangeNotification, object: state, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.readPointerLock() }
                }
            }
            updateCaptureRequest()
        }

        private func readPointerLock() {
            guard let scene = inputView?.window?.windowScene else { return }
            let state = scene.pointerLockState
            let locked = state?.isLocked == true
            if capturePolicy.systemLocked != locked {
                capturePolicy.systemLocked = locked
                NSLog("PLANK mouse capture: requested=%d stateAvailable=%d locked=%d",
                      capturePolicy.shouldRequest ? 1 : 0, state != nil ? 1 : 0, locked ? 1 : 0)
            }
            mouseCapture?.report(stateAvailable: state != nil, locked: locked)
        }

        // Pointer-region requests follow the actual system pointer; they do
        // not depend on GCMouse's raw motion callback remaining installed.
        func pointerInteraction(_ interaction: UIPointerInteraction,
                                regionFor request: UIPointerRegionRequest,
                                defaultRegion: UIPointerRegion) -> UIPointerRegion? {
            guard !controlsPresented else { return nil }
            if request.location != pointerRequestLocation {
                pointerRequestLocation = request.location
                if pointerRequestLogBudget > 0 {
                    pointerRequestLogBudget -= 1
                    NSLog("PLANK mouse pointer: absolute region update")
                }
                absolutePointer(request.location)
            }
            return defaultRegion
        }

        func pointerInteraction(_ interaction: UIPointerInteraction,
                                styleFor region: UIPointerRegion) -> UIPointerStyle? {
            controlsPresented ? nil : UIPointerStyle.hidden()
        }

        private static func wheelStepAmount(_ value: CGFloat) -> Int16 {
            guard value.isFinite else { return 0 }
            guard value != 0 else { return 0 }
            let ticks = Int16(min(12, max(1, (abs(value) / 32).rounded())))
            return value > 0 ? ticks * 120 : -ticks * 120
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let wheel = scrollView as? WheelCaptureScrollView,
                  !wheel.isRecentering,
                  wheel.hasWheelGeometry else { return }
            let delta = CGPoint(
                x: scrollView.contentOffset.x - wheel.centerOffset.x,
                y: scrollView.contentOffset.y - wheel.centerOffset.y
            )
            guard delta.x != 0 || delta.y != 0 else { return }
            wheel.recenter()
            guard !capturePolicy.usesRawInput else { return }
            let vertical = Self.wheelStepAmount(-delta.y)
            let horizontal = Self.wheelStepAmount(-delta.x)
            if vertical != 0 || horizontal != 0 {
                onScroll(vertical, horizontal)
            }
        }

        @objc func handleHover(_ recognizer: UIHoverGestureRecognizer) {
            guard let view = recognizer.view else { return }
            switch recognizer.state {
            case .began, .changed:
                // On visionOS gaze also drives hover. Once a physical mouse has
                // been observed, only hover paired with recent mouse motion may
                // move the remote pointer; merely looking at the window cannot.
                if sawPhysicalMouseMotion &&
                    CACurrentMediaTime() - lastPhysicalMouseMotion > 0.25 {
                    return
                }
                let location = recognizer.location(in: view)
                absolutePointer(location)
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer is UIHoverGestureRecognizer ||
                otherGestureRecognizer is UIHoverGestureRecognizer
        }
    }
}

// An indirect-pointer touch spans the physical button's down-to-up interval.
// Tap recognizers only fire on release, and pan recognizers wait for movement,
// so neither can faithfully represent a stationary click and hold.
private final class PhysicalMousePressRecognizer: UIGestureRecognizer {
    var onPointer: ((CGPoint) -> Void)?
    var onButton: ((UInt8, Bool) -> Void)?
    private weak var activeTouch: UITouch?
    private var activeButton: UInt8?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard activeTouch == nil,
              let touch = touches.first(where: { $0.type == .indirectPointer }),
              let view else { return }
        let mask = event.buttonMask
        let button: UInt8
        if mask.contains(.button(3)) {
            button = 2 // Moonlight middle
        } else if mask.contains(.secondary) {
            button = 3 // Moonlight right
        } else {
            button = 1
        }
        activeTouch = touch
        activeButton = button
        onPointer?(touch.location(in: view))
        onButton?(button, true)
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let activeTouch, touches.contains(activeTouch), let view else { return }
        onPointer?(activeTouch.location(in: view))
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard let activeTouch, touches.contains(activeTouch) else { return }
        if let view { onPointer?(activeTouch.location(in: view)) }
        releaseIfNeeded()
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        guard let activeTouch, touches.contains(activeTouch) else { return }
        releaseIfNeeded()
        state = .cancelled
    }

    func releaseIfNeeded() {
        if let activeButton { onButton?(activeButton, false) }
        activeTouch = nil
        activeButton = nil
    }

    override func reset() {
        releaseIfNeeded()
        super.reset()
    }
}

private final class WheelCaptureScrollView: UIScrollView {
    private(set) var isRecentering = false
    private(set) var hasWheelGeometry = false

    var centerOffset: CGPoint {
        CGPoint(x: bounds.width, y: bounds.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let size = CGSize(width: bounds.width * 3, height: bounds.height * 3)
        guard contentSize != size else { return }
        isRecentering = true
        hasWheelGeometry = false
        contentSize = size
        contentOffset = centerOffset
        hasWheelGeometry = true
        isRecentering = false
    }

    func recenter() {
        isRecentering = true
        contentOffset = centerOffset
        isRecentering = false
    }
}
