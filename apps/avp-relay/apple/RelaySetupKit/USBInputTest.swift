// SPDX-License-Identifier: GPL-3.0-or-later
import Combine
import Foundation

public enum RelayUSBKind: String, Sendable {
    case keyboard, mouse

    public var title: String { self == .keyboard ? "Keyboard" : "Mouse" }
    public var symbol: String { self == .keyboard ? "keyboard" : "computermouse" }
}

struct USBPreviewCommand: Encodable {
    let version = 1, id = 1, op = "usb-preview"
    let action: String
    let kind: String?
    let device: String?

    init(starting target: RelayUSBDevice? = nil) {
        action = target == nil ? "read" : "start"
        kind = target?.kind
        device = target?.id
    }
}

enum USBPreviewSample: Equatable {
    case keyboard(held: Set<Int>, taps: Set<Int>)
    case mouse(buttons: Int, pressed: Int, x: Int, y: Int, wheel: Int, horizontal: Int)

    static func decode(_ data: Data, for kind: RelayUSBKind) throws -> Self {
        struct Reply: Decodable {
            struct Sample: Decodable {
                let held, taps, motion: [Int]?
                let buttons, pressed: Int?
            }
            let version: Int, id: Int, ok: Bool
            let kind: String?, error: String?, sample: Sample?
        }
        guard data.count <= 2048 else { throw RelaySetupError.protocolError }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard reply.version == 1, reply.id == 1 else { throw RelaySetupError.protocolError }
        guard reply.ok else {
            throw RelaySetupError.rejected(reply.error ?? "Unable to test the device.")
        }
        guard reply.kind == kind.rawValue, let sample = reply.sample else { throw RelaySetupError.protocolError }
        switch kind {
        case .keyboard:
            guard sample.buttons == nil, sample.pressed == nil, sample.motion == nil,
                  let down = sample.held, let taps = sample.taps,
                  [down, taps].allSatisfy({ keys in
                      keys.count <= 120 && Set(keys).count == keys.count &&
                          keys.allSatisfy { (4...115).contains($0) || (224...231).contains($0) }
                  }) else { throw RelaySetupError.protocolError }
            return .keyboard(held: Set(down), taps: Set(taps))
        case .mouse:
            guard sample.held == nil, sample.taps == nil, let buttons = sample.buttons,
                  let pressed = sample.pressed, (0...7).contains(buttons), (0...7).contains(pressed),
                  let motion = sample.motion, motion.count == 4,
                  motion.allSatisfy({ Int16(exactly: $0) != nil }) else { throw RelaySetupError.protocolError }
            return .mouse(buttons: buttons, pressed: pressed, x: motion[0], y: motion[1],
                          wheel: motion[2], horizontal: motion[3])
        }
    }
}

/// Only currently held keys and a brief flash for a quick tap. No text field,
/// key history, clipboard, persistent state or logging of any input values.
public struct USBTestDisplay: Equatable, Sendable {
    public fileprivate(set) var keys = Set<Int>()
    public fileprivate(set) var chord: [Int] = []
    public fileprivate(set) var buttons = 0
    public fileprivate(set) var x = 0.5
    public fileprivate(set) var y = 0.5
    public fileprivate(set) var wheel = 0
    public fileprivate(set) var horizontal = 0
}

@MainActor
public final class RelayUSBTestReadings: ObservableObject {
    @Published public private(set) var display = USBTestDisplay()
    @Published public private(set) var live = false
    private var flashes = [Int: TimeInterval]()
    private var chordUntil: TimeInterval = 0

    func clear() {
        display = USBTestDisplay()
        live = false
        flashes.removeAll()
        chordUntil = 0
    }

    func accept(_ sample: USBPreviewSample, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        var next = display
        if !flashes.isEmpty { flashes = flashes.filter { $0.value > now } }
        switch sample {
        case let .keyboard(held, taps):
            for key in taps { flashes[key] = now + 0.16 }
            next.keys = held.union(flashes.keys)
            if !taps.isEmpty {
                next.chord = held.union(taps).sorted { ($0 < 224 ? 1 : 0, $0) < ($1 < 224 ? 1 : 0, $1) }
                chordUntil = now + 0.75
            } else if now >= chordUntil {
                next.chord = held.sorted()
            }
        case let .mouse(buttons, pressed, dx, dy, wheel, horizontal):
            for bit in [1,2,4] where pressed & bit != 0 { flashes[bit] = now + 0.14 }
            next.buttons = flashes.keys.reduce(buttons, |)
            next.x = min(1, max(0, next.x + Double(dx) / 540))
            next.y = min(1, max(0, next.y + Double(dy) / 300))
            next.wheel += wheel
            next.horizontal += horizontal
        }
        if display != next { display = next }
        if !live { live = true }
    }

    public func center() {
        var next = display
        next.x = 0.5
        next.y = 0.5
        next.wheel = 0
        next.horizontal = 0
        display = next
    }
}

extension SetupCoordinator {
    public func startUSBTest(_ kind: RelayUSBKind, device: RelayUSBDevice) {
        guard canUseUSBInput, let address = state.address, device.kind == kind.rawValue,
              usbStatus?.previewVersion == 1, !device.active,
              let sameKind = usbStatus?.devices?.filter({ $0.kind == kind.rawValue }),
              sameKind.count == 1, sameKind.first?.id == device.id,
              let id = state.beginCheck() else { return }
        testingUSB = kind
        usbMessage = ""
        usbTest.clear()
        task = Task { [weak self] in
            guard let self else { return }
            await self.networkRefresh.cancelAndWait()
            defer {
                if self.state.operation == id {
                    self.usbTest.clear()
                    self.testingUSB = nil
                    self.state.cancel()
                    self.task = nil
                }
            }
            do {
                try Task.checkCancellation()
                guard let relayKey = try self.keys.relayKey(address), relayKey == self.handoffManagementIdentity
                else { throw RelaySetupError.invalidStoredKey }
                let key = try self.keys.clientKey()
                let start = try JSONEncoder().encode(USBPreviewCommand(starting: device))
                let read = try JSONEncoder().encode(USBPreviewCommand())
                let deadline = ContinuousClock.now + .seconds(60)
                // Keep one pinned, encrypted management connection. A read
                // cannot start a new test or move the test to another relay.
                try await self.client.withManagementSession {
                    var request = start
                    while ContinuousClock.now < deadline {
                        try Task.checkCancellation()
                        let tick = ContinuousClock.now
                        let replies = try await self.client.managementRequests(address: address,
                            privateKey: key, relayKey: relayKey, payloads: [request])
                        try Task.checkCancellation()
                        guard self.state.operation == id, self.testingUSB == kind, self.state.address == address,
                              let bytes = replies.first else { throw CancellationError() }
                        self.usbTest.accept(try USBPreviewSample.decode(bytes, for: kind))
                        request = read
                        try await Task.sleep(until: tick + .milliseconds(25), clock: .continuous)
                    }
                }
                self.usbMessage = "Test finished. Start again to keep testing."
            } catch is CancellationError {
                // The management connection closes before the reservation clears.
            } catch {
                guard self.state.operation == id, !Task.isCancelled else { return }
                self.usbMessage = error.localizedDescription
            }
        }
    }

    public func stopUSBTest() {
        guard testingUSB != nil else { return }
        usbTest.clear()
        task?.cancel()
    }
}

public enum USBKeyLabel {
    private static let named: [Int: String] = [
        40: "Return", 41: "Esc", 42: "Backspace", 43: "Tab", 44: "Space",
        45: "−", 46: "=", 47: "[", 48: "]", 49: "\\", 50: "#", 51: ";", 52: "'", 53: "`",
        54: ",", 55: ".", 56: "/", 57: "Caps Lock", 70: "Print Screen", 71: "Scroll Lock",
        72: "Pause", 73: "Insert", 74: "Home", 75: "Page Up", 76: "Delete", 77: "End",
        78: "Page Down", 79: "→", 80: "←", 81: "↓", 82: "↑", 83: "Num Lock",
        84: "Keypad /", 85: "Keypad ×", 86: "Keypad −", 87: "Keypad +", 88: "Keypad Enter",
        99: "Keypad .", 100: "ISO \\", 101: "Menu", 102: "Power", 103: "Keypad =",
        224: "Left Ctrl", 225: "Left Shift", 226: "Left Alt", 227: "Left Super",
        228: "Right Ctrl", 229: "Right Shift", 230: "Right Alt", 231: "Right Super"
    ]

    public static func name(_ usage: Int) -> String {
        switch usage {
        case 4...29: String(UnicodeScalar(usage + 61)!)
        case 30...39: String((usage - 29) % 10)
        case 58...69: "F\(usage - 57)"
        case 89...98: "Keypad \((usage - 88) % 10)"
        case 104...115: "F\(usage - 91)"
        default: named[usage] ?? "Key \(usage)"
        }
    }

    public static func keycap(_ usage: Int) -> String {
        switch usage {
        case 40: "↵"
        case 42: "⌫"
        case 57: "Caps"
        case 224, 228: "Ctrl"
        case 225, 229: "Shift"
        case 226, 230: "Alt"
        case 227, 231: "⌘"
        default: name(usage)
        }
    }
}

extension USBTestDisplay {
    private func scrollLabel(_ ticks: Int, positive: String, negative: String) -> String {
        guard ticks != 0 else { return "0" }
        let distance = (Double(abs(ticks)) / 120).formatted(.number.precision(.fractionLength(0...2)))
        return (ticks > 0 ? positive : negative) + " " + distance
    }

    public var wheelLabel: String { scrollLabel(wheel, positive: "↑", negative: "↓") }
    public var horizontalLabel: String { scrollLabel(horizontal, positive: "→", negative: "←") }
}
