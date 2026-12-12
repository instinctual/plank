import Foundation

// Original five-key pad preferences and their legacy migration vocabulary.
// Expanded consented bindings use PlankControlKeyCatalog separately.
enum PlankPencilModifier: UInt16, CaseIterable, Sendable {
    case shift = 0x10, control = 0x11, option = 0x12, command = 0x5B, space = 0x20
    var title: String {
        switch self { case .shift: "Shift"; case .control: "Ctrl"; case .option: "Option"; case .command: "⌘"; case .space: "Space" }
    }
}

// The shortcut pad and local keyboard share the Host's key state. Only the
// last owner releases a key; physical keyboard repeat remains available.
struct PlankPencilKeyOwnership {
    enum Source: Hashable { case local, pad }
    typealias Event = PlankControlKeyEvent
    private var owners: [UInt16: Set<Source>] = [:]
    mutating func update(code: UInt16, pressed: Bool, modifiers: UInt8 = 0, source: Source) -> Event? {
        let tracked = PlankControlKeyCatalog.supports(code)
        let previous = owners[code] ?? []
        var next = previous
        if tracked {
            if pressed { next.insert(source) } else { next.remove(source) }
            owners[code] = next.isEmpty ? nil : next
        }
        // A cancelled key can carry stale flags. Derive the pad's modifiers
        // and both physical Command keys from live ownership in one pass.
        var localMask: UInt8 = 0
        var padMask: UInt8 = 0
        for (held, sources) in owners {
            let mask = PlankControlKeyCatalog.modifierMask(held)
            if sources.contains(.local) { localMask |= mask }
            if sources.contains(.pad) { padMask |= mask }
        }
        var localModifiers = source == .local ? modifiers & 15 : localMask
        if source == .local {
            let mask = PlankControlKeyCatalog.modifierMask(code)
            if pressed { localModifiers |= mask }
            else if localMask & mask == 0 { localModifiers &= ~mask }
        }
        let event = Event(code: code, pressed: pressed, modifiers: localModifiers | padMask)
        guard tracked else { return event }
        if pressed {
            return previous.isEmpty || (source == .local && previous.contains(.local)) ? event : nil
        }
        return next.isEmpty && (previous.contains(source) || (source == .local && previous.isEmpty)) ? event : nil
    }
    mutating func retirePad() -> [Event] {
        owners.keys.sorted {
            let left = PlankControlKeyCatalog.modifierMask($0), right = PlankControlKeyCatalog.modifierMask($1)
            return left == right ? $0 < $1 : (left == 0 || (right != 0 && left > right))
        }.filter { owners[$0]?.contains(.pad) == true }.compactMap {
            update(code:$0,pressed:false,source:.pad)
        }
    }
}
