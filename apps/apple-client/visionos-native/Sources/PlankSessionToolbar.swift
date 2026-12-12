import Combine
import Foundation

// Visibility never takes desktop input. Only an open panel owns input.
struct PlankSessionToolbar: Equatable, Sendable {
    static let performanceWindowID = "plank-performance"

    enum Panel: String, Sendable {
        case performance = "Performance"
        case video = "Video details"
        case target = "Encoder Target"
        case audio = "Audio"
        case pen = "Tablet"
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

/// One immutable sample per second. Displaying the toolbar does not
/// activate diagnostic logging or publish changes to the desktop surface.
struct PlankToolbarReadings: Equatable, Sendable {
    var fps: Double?
    var videoMbps: Double?
    var lossBefore: Float?
    var lossAfter: Float?
    var rttMilliseconds: Int?
    var decodedFPS: Double?
    var decodeMilliseconds: Double?
    var receivedFrames: UInt64?
    var decodedFrames: UInt64?
    var droppedFrames: UInt64?

    var fpsText: String { fps.map { String(format: "%.1f", $0) } ?? "—" }
    var videoText: String { videoMbps.map { String(format: "%.1f Mbps", $0) } ?? "—" }
    var rttText: String { rttMilliseconds.map { $0 > 999 ? ">999 ms" : "\($0) ms" } ?? "—" }
    var beforeText: String { lossBefore.map { String(format: "%.3f%%", $0) } ?? "—" }
    var afterText: String { lossAfter.map { String(format: "%.3f%%", $0) } ?? "—" }
    var decodedText: String { decodedFPS.map { String(format: "%.1f fps", $0) } ?? "—" }
    var decodeText: String { decodeMilliseconds.map { String(format: "%.1f ms", $0) } ?? "—" }
}

@MainActor
final class PlankToolbarMetrics: ObservableObject {
    @Published var readings = PlankToolbarReadings()
}
