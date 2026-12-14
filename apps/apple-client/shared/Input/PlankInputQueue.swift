import Foundation

/// Existing type-7 normalized pen. Orientation is tilt direction, not barrel roll.
struct PlankNormalizedPen: Sendable, Equatable {
    enum Phase: UInt8, Sendable { case hover = 0, down = 1, up = 2, move = 3, cancel = 4, leave = 6 }
    var phase: Phase
    var x: Float
    var y: Float
    var pressureOrDistance: Float
    var tilt: UInt8
    var rotation: UInt16
}

enum PlankInputEvent: Sendable {
    case pointer(x: UInt16, y: UInt16, maximumX: UInt16, maximumY: UInt16)
    case button(number: UInt8, pressed: Bool)
    case scroll(vertical: Int16, horizontal: Int16)
    case key(code: UInt16, pressed: Bool, modifiers: UInt8)
    case text(Data)
    case rawHid(Data)
    case pen(PlankNormalizedPen)
}

final class PlankInputQueue: @unchecked Sendable {
    let audioID = UUID()
    private let lock = NSLock()
    // A session-local request. Only the video worker touches its endpoint.
    private var pictureRequested = false
    func requestPicture() { lock.withLock { pictureRequested = true } }
    func takePictureRequest() -> Bool {
        lock.withLock {
            defer { pictureRequested = false }
            return pictureRequested
        }
    }
    private let wakeups: AsyncStream<Void>
    private let wakeupContinuation: AsyncStream<Void>.Continuation
    private var events: [PlankInputEvent] = []
    // Per pending batch. Keep room for terminal pen/keyboard releases and
    // a Relay SUSPEND even when accessory input hits its admission limit.
    static let maximumReports = 256
    static let maximumDataBytes = 256 * 1024
    private var dataBytes = 0
    private var stopped = false
    private var overflow = false
    var isStopped: Bool { lock.withLock { stopped } }
    var overloaded: Bool { lock.withLock { overflow } }
#if PLANK_NATIVE_MAC_WACOM
    // Presentation ownership only. This does not decode or change HID payloads,
    // their ordering, capture, or transport behavior.
    private var mouseOwnsPointer = false
    var nativeMouseOwnsPointer: Bool {
        lock.lock(); defer { lock.unlock() }
        return mouseOwnsPointer
    }
    private func observePointerSource(_ event: PlankInputEvent) {
        if case .pointer = event { mouseOwnsPointer = true }
        if case let .pen(pen) = event, pen.phase != .cancel, pen.phase != .leave {
            mouseOwnsPointer = false
        }
        if case let .rawHid(frame) = event, frame.count >= 20,
           frame[6] == 3, frame[7] == 0 { mouseOwnsPointer = false } // Existing registered-Relay presentation path; local USB uses the filtered callback.
    }
#endif
    // Bounded diagnostics only: timings and counts, never event contents.
    private var oldestEnqueueTime: UInt64 = 0
    private var highWaterDepth = 0
    private var maxDrainAge: UInt64 = 0

    init() {
        (wakeups, wakeupContinuation) = AsyncStream<Void>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
    }

    var signals: AsyncStream<Void> { wakeups }

    func append(_ event: PlankInputEvent) {
        _ = enqueue(event, accessory: false)
    }

    // Local and relayed physical devices can hold the same control. Only
    // the last owner releases it. Accessed under the queue lock.
    private var keys: [UInt16: UInt8] = [:]
    private var buttons: [UInt8: UInt8] = [:]
    private var inputEnabled = true
    private var tabletEnabled = true

    func appendUSB(_ event: PlankInputEvent) {
        _ = enqueue(event, accessory: false, usb: true)
    }

    func setDesktopInput(_ active: Bool, controlsPresented: Bool = false) {
        lock.lock()
        tabletEnabled = active
        let enabled = active && !controlsPresented
        guard !stopped, enabled != inputEnabled else { lock.unlock(); return }
        inputEnabled = enabled
        guard !enabled else { lock.unlock(); return }
        guard events.count + buttons.count + keys.count <= Self.maximumReports + 32 else {
            // Use the same fail-closed policy as regular queue overflow.
            overloadLocked()
            lock.unlock()
            wakeupContinuation.finish()
            return
        }
        let wake = events.isEmpty
        for button in buttons.keys.sorted() { events.append(.button(number: button, pressed: false)) }
        for code in keys.keys.sorted() { events.append(.key(code: code, pressed: false, modifiers: 0)) }
        buttons.removeAll()
        keys.removeAll()
        highWaterDepth = max(highWaterDepth, events.count)
        let notify = wake && !events.isEmpty
        if notify { oldestEnqueueTime = DispatchTime.now().uptimeNanoseconds }
        lock.unlock()
        if notify { wakeupContinuation.yield(()) }
    }

    private func overloadLocked() {
        overflow = true
        stopped = true
        events.removeAll()
        dataBytes = 0
    }

    // Rejection is handled by the producer, before accepting more reports
    // from that generation. No arbitrary raw report can be coalesced.
    func offerRelayFrame(_ frame: Data) -> Bool {
        enqueue(.rawHid(frame), accessory: true)
    }

    private func enqueue(_ event: PlankInputEvent, accessory: Bool,
                         observeSource: Bool = true, usb: Bool = false) -> Bool {
        lock.lock()
        guard !stopped else { lock.unlock(); return false }
        var event = event
        if case let .rawHid(frame) = event {
            // Always allow descriptor/control traffic and the terminal SUSPEND.
            // A report racing the asynchronous route change belongs to the old desktop.
            if !tabletEnabled && frame.count >= 8 && frame[6] == 3 && frame[7] == 0 {
                lock.unlock()
                return true
            }
        } else if !inputEnabled {
            lock.unlock()
            return true
        }
        let source: UInt8 = usb ? 2 : 1
        switch event {
        case let .key(code, down, flags):
            let old = keys[code] ?? 0
            let next = down ? old | source : old & ~source
            keys[code] = next == 0 ? nil : next
            if down ? old != 0 && old & source == 0 : next != 0 {
                lock.unlock()
                return true
            }
            let combined = keys.keys.reduce(flags) { $0 | PlankControlKeyCatalog.modifierMask($1) }
            event = .key(code: code, pressed: down, modifiers: combined)
        case let .button(number, down):
            let old = buttons[number] ?? 0
            let next = down ? old | source : old & ~source
            buttons[number] = next == 0 ? nil : next
            if down ? old != 0 : next != 0 {
                lock.unlock()
                return true
            }
        default: break
        }
        let bytes: Int
        switch event {
        case .text(let data), .rawHid(let data): bytes = data.count
        default: bytes = 0
        }
        if case .pointer = event, case .pointer? = events.last {
            events[events.count - 1] = event
            lock.unlock()
            return true
        }
        let eventLimit = Self.maximumReports + (accessory ? 0 : 32)
        let byteLimit = Self.maximumDataBytes + (accessory ? 0 : 4096)
        guard events.count < eventLimit, bytes <= byteLimit - dataBytes else {
            if !accessory {
                // Losing a terminal edge could leave a key held on the Host.
                // Halt this generation and let session teardown release input.
                overloadLocked()
            }
            lock.unlock()
            if !accessory { wakeupContinuation.finish() }
            return false
        }
#if PLANK_NATIVE_MAC_WACOM
        if observeSource { observePointerSource(event) }
#endif
        let shouldWake = events.isEmpty
        if shouldWake { oldestEnqueueTime = DispatchTime.now().uptimeNanoseconds }
        events.append(event)
        dataBytes += bytes
        highWaterDepth = max(highWaterDepth, events.count)
        lock.unlock()
        if shouldWake { wakeupContinuation.yield(()) }
        return true
    }

#if PLANK_NATIVE_MAC_WACOM
    // Only the physical worker's descriptor-filtered activity signal selects
    // tablet ownership for local USB input; raw status traffic never does.
    func observeNativeTabletActivity() {
        lock.lock(); defer { lock.unlock() }
        guard !stopped else { return }
        mouseOwnsPointer = false
    }

    // Refuse a congested or stopped sender; the capture worker then releases
    // and retries rather than losing a tip/button transition silently.
    func offerNativeRawHid(_ frame: Data) -> Bool {
        enqueue(.rawHid(frame), accessory: true, observeSource: false)
    }
#endif

    // Controls submit one ordered chord, including every modifier transition.
    // Capacity is reserved for the complete batch under one lock; a refused
    // batch adds no partial key state to the sender queue.
    func offerControlKeys(_ batch: [PlankControlKeyEvent]) -> Bool {
        guard batch.count <= 256,
              batch.allSatisfy(\.isValid) else { return false }
        lock.lock()
        guard !stopped else { lock.unlock(); return false }
        // Adding/removing a duplicate owner may need no Host edge. Existing
        // unrelated traffic cannot reject that ownership-only transaction.
        guard !batch.isEmpty else { lock.unlock(); return true }
        guard events.count <= 256 - batch.count else { lock.unlock(); return false }
        let shouldWake = events.isEmpty
        if shouldWake { oldestEnqueueTime = DispatchTime.now().uptimeNanoseconds }
        for edge in batch {
            events.append(.key(code: edge.code, pressed: edge.pressed, modifiers: edge.modifiers))
        }
        highWaterDepth = max(highWaterDepth,events.count)
        lock.unlock()
        if shouldWake { wakeupContinuation.yield(()) }
        return true
    }

#if PLANK_PENCIL_RELAY_RECEIVER
    // Squeeze positions and clicks together, without presenting the parked
    // physical Mac mouse as the active pointer. Refuse the whole gesture if
    // there is insufficient room for both button edges.
    func offerPencilRelayRightClick(x: UInt16, y: UInt16, maximumX: UInt16, maximumY: UInt16) -> Bool {
        lock.lock()
        guard !stopped, events.count <= 253 else { lock.unlock(); return false }
        let shouldWake = events.isEmpty
        if shouldWake { oldestEnqueueTime = DispatchTime.now().uptimeNanoseconds }
        events.append(.pointer(x:x,y:y,maximumX:maximumX,maximumY:maximumY))
        events.append(.button(number:3,pressed:true))
        events.append(.button(number:3,pressed:false))
#if PLANK_NATIVE_MAC_WACOM
        mouseOwnsPointer = false
#endif
        highWaterDepth = max(highWaterDepth,events.count)
        lock.unlock()
        if shouldWake { wakeupContinuation.yield(()) }
        return true
    }
    // New source-specific admission: do not expand the shared sender queue
    // indefinitely if the workstation stops accepting input. Terminal release
    // requests remain the existing upstream sender-lifetime boundary.
    func offerPencilRelayPen(_ pen: PlankNormalizedPen) -> Bool {
        lock.lock()
        guard !stopped else { lock.unlock(); return false }
        let shouldWake = events.isEmpty
        if (pen.phase == .move || pen.phase == .hover),
           case let .pen(previous)? = events.last, previous.phase == pen.phase {
            events[events.count-1] = .pen(pen)
        } else {
            guard events.count < 256 else { lock.unlock(); return false }
            if shouldWake { oldestEnqueueTime = DispatchTime.now().uptimeNanoseconds }
            events.append(.pen(pen))
        }
#if PLANK_NATIVE_MAC_WACOM
        observePointerSource(.pen(pen))
#endif
        highWaterDepth = max(highWaterDepth,events.count)
        lock.unlock()
        if shouldWake { wakeupContinuation.yield(()) }
        return true
    }
#endif

    func drain() -> [PlankInputEvent] {
        lock.lock()
        let drained = events
        if !drained.isEmpty {
            maxDrainAge = max(maxDrainAge,
                              DispatchTime.now().uptimeNanoseconds - oldestEnqueueTime)
        }
        events.removeAll(keepingCapacity: true)
        dataBytes = 0
        lock.unlock()
        return drained
    }

    var diagnostics: PlankInputQueueDiagnostics {
        lock.lock()
        defer { lock.unlock() }
        return PlankInputQueueDiagnostics(
            dataBytes: dataBytes, depth: events.count,
            oldestAgeNanos: events.isEmpty ? 0 :
                DispatchTime.now().uptimeNanoseconds - oldestEnqueueTime,
            highWaterDepth: highWaterDepth,
            maxDrainAgeNanos: maxDrainAge
        )
    }

    func stop() {
        lock.lock()
        stopped = true
        events.removeAll(keepingCapacity: true)
        dataBytes = 0
        lock.unlock()
        wakeupContinuation.finish()
    }
}

struct PlankInputQueueDiagnostics: Sendable {
    let dataBytes: Int
    let depth: Int
    let oldestAgeNanos: UInt64
    let highWaterDepth: Int
    let maxDrainAgeNanos: UInt64
}
