// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import CoreGraphics

/// The route acknowledgement is a barrier in the ordered encrypted stream.
/// No input is accepted from an earlier route, even after returning to it.
struct PlankRelayRoute {
    private(set) var id: UInt32 = 0
    private(set) var mask: UInt8 = 0
    private(set) var acknowledged = false
    mutating func select(_ mask: UInt8) -> Data? {
        guard mask <= 7, id < UInt32.max else { return nil }
        id += 1
        self.mask = mask
        acknowledged = false
        var bytes = Data([mask])
        for i in 0..<4 { bytes.append(UInt8(truncatingIfNeeded: id >> (8*i))) }
        return bytes
    }
    mutating func acknowledge(_ data: Data) -> Bool {
        guard data.count == 5, id != 0 else { return false }
        var n: UInt32 = 0
        for i in 0..<4 { n |= UInt32(data[1+i]) << (8*i) }
        if n < id { return true } // Rapid consecutive switches.
        guard n == id, mask == data[0], !acknowledged else { return false }
        acknowledged = true
        return true
    }
}

/// Keep the bookmark choice distinct from what the Linux relay reports.
enum PlankUSBInputStatus: Equatable, Sendable {
    case connecting, paused, unavailable, needsUpdate
    case connected(present: UInt8)

    func label(_ device: UInt8, enabled: UInt8) -> String {
        guard enabled & device != 0 else { return "Off in bookmark" }
        switch self {
        case .connecting: return "Connecting…"
        case .paused: return "Paused"
        case .unavailable: return "Relay unavailable"
        case .needsUpdate: return "Update relay"
        case let .connected(mask): return mask & device != 0 ? "Ready" : "Not connected"
        }
    }

    var hasDevice: Bool {
        if case let .connected(mask) = self { return mask != 0 }
        return false
    }
}

/// Physical input is decoded only inside the authenticated, active route.
/// The transport already has keyboard, absolute mouse and wheel messages.
struct PlankRelayInput {
    var width = 0
    var height = 0
    var cursor: CGPoint?
    private var position = PlankCapturedMousePosition()
    private var buttons = PlankMouseButtons()
    private var keys: [UInt16: UInt16] = [:]
    private var lastMove: UInt64 = 0
    private(set) var present: UInt8 = 0

    private var modifiers: UInt8 {
        keys.values.reduce(UInt8(0)) { $0 | PlankControlKeyCatalog.modifierMask($1) }
    }

    mutating func reset(keeping mask: UInt8 = 0, emit: (PlankInputEvent) -> Void) {
        present &= mask
        if mask & 4 == 0 {
            for number in buttons.releaseAll() { emit(.button(number: number, pressed: false)) }
            position.reset()
            lastMove = 0
        }
        if mask & 2 == 0 {
            let held = Set(keys.values)
            keys.removeAll()
            for code in held.sorted() { emit(.key(code: code, pressed: false, modifiers: 0)) }
        }
    }

    mutating func penMoved() {
        if !buttons.isHolding { position.reset() }
    }

    mutating func receive(_ data: Data, allowed: UInt8, emit: (PlankInputEvent) -> Void) -> Bool {
        guard data.count == 10 else { return false }
        func word(_ offset: Int) -> UInt16 { UInt16(data[offset]) | UInt16(data[offset+1]) << 8 }
        func signed(_ offset: Int) -> Int16 { Int16(bitPattern: word(offset)) }
        let kind = data[0], value = data[1]
        if kind == 0 {
            guard value & ~allowed == 0, value & ~6 == 0 else { return false }
            reset(keeping: value, emit: emit)
            present = value
            return true
        }
        guard kind & allowed & present != 0 else { return false }
        if kind == 2 {
            let usage = word(2)
            guard value <= 1 else { return false }
            // Linux supplies real HID usages, including Print Screen and Pause.
            guard let code = plankVirtualKey(for: Int(usage), functionKeyMode: .appleExtended) else { return true }
            if value == 1 {
                let alreadyHeld = keys.values.contains(code)
                keys[usage] = code
                if alreadyHeld { return true }
            } else {
                guard keys.removeValue(forKey: usage) != nil, !keys.values.contains(code) else { return true }
            }
            emit(.key(code: code, pressed: value == 1, modifiers: modifiers))
            return true
        }
        guard kind == 4, value <= 7 else { return false }
        guard width > 1, height > 1, width <= 65536, height <= 65536 else { return true }
        let bounds = CGRect(x: 0, y: 0, width: width - 1, height: height - 1)
        let now = DispatchTime.now().uptimeNanoseconds
        if !buttons.isHolding && (position.point == nil || now &- lastMove > 150_000_000), let cursor {
            position.anchor(cursor, in: bounds)
        }
        if signed(2) != 0 || signed(4) != 0 {
            // USB relative counts map directly to desktop pixels. The
            // headset's GCMouse slider scales a different input source.
            if let p = position.move(x: Double(signed(2)), y: -Double(signed(4)), in: bounds) {
                emit(.pointer(x: UInt16(p.x.rounded()), y: UInt16(p.y.rounded()),
                              maximumX: UInt16(width-1), maximumY: UInt16(height-1)))
            }
            lastMove = now
        }
        for n: UInt8 in 1...3 {
            let down = value & (1 << (n-1)) != 0
            if buttons.transition(n, pressed: down, source: 1) { emit(.button(number: n, pressed: down)) }
        }
        if signed(6) != 0 || signed(8) != 0 { emit(.scroll(vertical: signed(6), horizontal: signed(8))) }
        return true
    }
}
