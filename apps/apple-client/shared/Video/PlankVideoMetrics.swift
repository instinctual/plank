import Combine
import Foundation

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

    var keyFrames: UInt64 = 0
    var frameGaps: UInt64 = 0
    var decoder = ""

    var summary: String {
        "Rendered \(fpsText) fps · decoded \(decodedText) · \(videoText) · RTT \(rttText)\n" +
        "Loss \(beforeText) → \(afterText) · drops \(droppedFrames ?? 0) · gaps \(frameGaps)\n" +
        "Received \(receivedFrames ?? 0) · decoded \(decodedFrames ?? 0) · keys \(keyFrames) · \(decodeText)\n\(decoder)"
    }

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
