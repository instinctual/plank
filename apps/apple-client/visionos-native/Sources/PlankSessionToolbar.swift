import Foundation

// Visibility never takes desktop input. Only an open panel owns input.
struct PlankSessionToolbar: Equatable, Sendable {
    static let performanceWindowID = "plank-performance"

    enum Panel: String, Sendable {
        case performance = "Performance"
        case video = "Video details"
        case target = "Encoder Target"
        case audio = "Audio"
        case pen = "Devices"
        case controls = "Session controls"
    }

    private(set) var expanded = false
    private(set) var pinned = false
    private(set) var panel: Panel?

    var autoHides: Bool { expanded && !pinned && panel == nil }

    mutating func restore(pinned: Bool) {
        self.pinned = pinned
        expanded = pinned
        panel = nil
    }

    mutating func reveal() { expanded = true }
    mutating func togglePin() { restore(pinned: !pinned) }

    mutating func show(_ value: Panel) {
        guard expanded else { return }
        panel = panel == value ? nil : value
    }

    mutating func dismiss(_ value: Panel) {
        if panel == value { panel = nil }
    }

    mutating func openPerformanceWindow(sessionActive: Bool) -> Bool {
        guard panel == .performance else { return false }
        dismiss(.performance)
        return sessionActive
    }

    mutating func hideIfIdle() {
        if autoHides { expanded = false }
    }
}
