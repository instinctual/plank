// SPDX-License-Identifier: GPL-3.0-or-later
import Combine
import Foundation

public enum RelayUSBKind: String, Sendable {
    case keyboard, mouse

    public var title: String { self == .keyboard ? "Keyboard" : "Mouse" }
    public var symbol: String { self == .keyboard ? "keyboard" : "computermouse" }
}

extension RelayUSBStatus {
    public var supportsLivePreview: Bool { previewVersion == USBPreviewCommand.current }
}

struct USBPreviewCommand: Encodable {
    static let current = 2
    let previewVersion = current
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
    case keyboard([Int])
    case mouse(buttons: Int, pressed: Int, x: Int, y: Int, wheel: Int, horizontal: Int)

    static func decode(_ data: Data, for kind: RelayUSBKind) throws -> Self {
        struct Reply: Decodable {
            struct Sample: Decodable {
                let strokes, motion: [Int]?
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
                  let strokes = sample.strokes, strokes.count <= 128,
                  strokes.allSatisfy({ (4...115).contains($0) || (260...371).contains($0) })
            else { throw RelaySetupError.protocolError }
            return .keyboard(strokes)
        case .mouse:
            guard sample.strokes == nil, let buttons = sample.buttons,
                  let pressed = sample.pressed, (0...7).contains(buttons), (0...7).contains(pressed),
                  let motion = sample.motion, motion.count == 4,
                  motion.allSatisfy({ Int16(exactly: $0) != nil }) else { throw RelaySetupError.protocolError }
            return .mouse(buttons: buttons, pressed: pressed, x: motion[0], y: motion[1],
                          wheel: motion[2], horizontal: motion[3])
        }
    }
}

/// The visible field owns the text. The relay only supplies USB positions
/// with Shift (bit 8) for the current poll. Never execute system shortcuts.
public struct RelayTypingField {
    public static let limit = 256
    public private(set) var text = ""
    private var capsLock = false

    public init() {}

    public mutating func replaceText(_ value: String) {
        text = String(value.prefix(Self.limit))
    }

    public mutating func type(_ strokes: [Int], at selection: Range<Int>) -> Int {
        var characters = Array(text)
        var start = min(characters.count, max(0, selection.lowerBound))
        var end = min(characters.count, max(start, selection.upperBound))
        for stroke in strokes {
            let usage = stroke & 255
            switch usage {
            case 57: capsLock.toggle(); continue
            case 42: // Backspace
                if start == end { start = max(0, start - 1) }
                characters.removeSubrange(start..<end)
            case 76: // Forward delete
                if start == end { end = min(characters.count, end + 1) }
                characters.removeSubrange(start..<end)
            case 80: start = start == end ? max(0, start - 1) : start
            case 79: start = start == end ? min(characters.count, end + 1) : end
            case 74: start = 0
            case 77: start = characters.count
            default:
                guard let character = character(usage, shifted: stroke & 256 != 0),
                      characters.count - (end - start) < Self.limit else { continue }
                characters.replaceSubrange(start..<end, with: [character])
                start += 1
            }
            end = start
        }
        text = String(characters)
        return start
    }

    private func character(_ usage: Int, shifted: Bool) -> Character? {
        switch usage {
        case 4...29: Character(UnicodeScalar(usage + (shifted != capsLock ? 61 : 93))!)
        case 30...39: Array(shifted ? "!@#$%^&*()" : "1234567890")[usage - 30]
        case 40, 88: "\n"
        case 44: " "
        case 45...56: Array(shifted ? "_+{}|~:\"~<>?" : "-=[]\\#;'`,./")[usage - 45]
        case 84...87: Array("/*-+")[usage - 84]
        case 89...98: Array("1234567890")[usage - 89]
        case 99: "."
        case 100: shifted ? "|" : "\\"
        case 103: "="
        default: nil
        }
    }
}

public struct USBTestDisplay: Equatable, Sendable {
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
    public let typing = PassthroughSubject<[Int], Never>()
    private var wheelUntil: TimeInterval = 0
    private var horizontalUntil: TimeInterval = 0

    func clear() {
        display = USBTestDisplay()
        live = false
        flashes.removeAll()
        wheelUntil = 0
        horizontalUntil = 0
    }

    func accept(_ sample: USBPreviewSample, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        var next = display
        if !flashes.isEmpty { flashes = flashes.filter { $0.value > now } }
        switch sample {
        case let .keyboard(strokes):
            if !strokes.isEmpty { typing.send(strokes) }
        case let .mouse(buttons, pressed, dx, dy, wheel, horizontal):
            for bit in [1,2,4] where pressed & bit != 0 { flashes[bit] = now + 0.14 }
            next.buttons = flashes.keys.reduce(buttons, |)
            next.x = min(1, max(0, next.x + Double(dx) / 540))
            next.y = min(1, max(0, next.y + Double(dy) / 300))
            if wheel != 0 {
                next.wheel = wheel.signum()
                wheelUntil = now + 0.18
            } else if now >= wheelUntil { next.wheel = 0 }
            if horizontal != 0 {
                next.horizontal = horizontal.signum()
                horizontalUntil = now + 0.18
            } else if now >= horizontalUntil { next.horizontal = 0 }
        }
        if display != next { display = next }
        if !live { live = true }
    }

}

extension SetupCoordinator {
    public func startUSBTest(_ kind: RelayUSBKind, device: RelayUSBDevice) {
        guard canUseUSBInput, let address = state.address, device.kind == kind.rawValue,
              usbStatus?.supportsLivePreview == true, !device.active,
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
                // Keep one pinned, encrypted management connection. A read
                // cannot start a new test or move the test to another relay.
                try await self.client.withManagementSession {
                    var request = start
                    while !Task.isCancelled {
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
