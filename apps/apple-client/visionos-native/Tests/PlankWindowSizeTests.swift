import Foundation
import CoreGraphics
import SwiftUI

@main
struct PlankWindowSizeTests {
    static func main() {
        testWindowControls()
        let suite = "plank.vision.window-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let id = UUID()
        let single = PlankWindowSize(bookmarkID: id, pixelWidth: 3840, pixelHeight: 2160)
        let dual = PlankWindowSize(bookmarkID: id, pixelWidth: 5120, pixelHeight: 2160)
        let other = PlankWindowSize(bookmarkID: UUID(), pixelWidth: 5120, pixelHeight: 2160)
        let standard = CGSize(width: 1280, height: 720)
        var gesture = PlankWindowSize.Gesture()

        precondition(single.preferred(in: defaults) == standard)
        precondition(!gesture.observe(width: 900, interactive: false, layout: single, defaults: defaults))
        precondition(single.preferred(in: defaults) == standard, "ignore programmatic layout")
        precondition(!gesture.observe(width: 1500, interactive: true, layout: single, defaults: defaults))
        gesture.observe(width: 1700, interactive: true, layout: single, defaults: defaults)
        precondition(single.preferred(in: defaults) == standard, "avoid writes during drag")
        precondition(gesture.observe(width: 1920, interactive: false, layout: single, defaults: defaults))
        precondition(!gesture.observe(width: 1920, interactive: false, layout: single, defaults: defaults),
                     "exactly one completion per drag")
        let restored = PlankWindowSize(bookmarkID: id, pixelWidth: 1920, pixelHeight: 1080)
        precondition(restored.preferred(in: defaults) == CGSize(width: 1920, height: 1080))
        precondition(dual.preferred(in: defaults) == CGSize(width: 1920, height: 810))
        precondition(other.preferred(in: defaults) == CGSize(width: 1280, height: 540))

        gesture.observe(width: 2560, interactive: true, layout: other, defaults: defaults)
        gesture.finish(layout: other, defaults: defaults)
        precondition(other.preferred(in: defaults).width == 2560, "keep width if locked or detached during a drag")
        for bad in [CGFloat.nan, .infinity, -1, 0, 639, 2561] {
            gesture.observe(width: bad, interactive: true, layout: single, defaults: defaults)
            gesture.observe(width: bad, interactive: false, layout: single, defaults: defaults)
        }
        precondition(single.preferred(in: defaults).width == 1920)
        gesture.observe(width: 640, interactive: true, layout: single, defaults: defaults)
        gesture.observe(width: 0, interactive: false, layout: single, defaults: defaults)
        precondition(single.preferred(in: defaults).width == 640, "ignore zero-sized teardown")
        PlankWindowSize.forgetBookmark(id, in: defaults)
        gesture.observe(width: 1600, interactive: false, layout: single, defaults: defaults)
        precondition(single.preferred(in: defaults) == standard, "removed bookmark stays forgotten")
        precondition(other.preferred(in: defaults).width == 2560, "independent bookmarks")
        print("Vision bookmark sizing, system controls, one-shot resize, deletion and aspect ratio passed.")
    }

    private static func testWindowControls() {
        var adjustment = PlankWindowAdjustment.inactive
        precondition(adjustment.systemOverlays(sessionActive: false) == .automatic)
        precondition(adjustment.systemOverlays(sessionActive: true) == .hidden,
                     "Hide the system controls from session start, even without a picture")

        let first = UUID()
        adjustment = .moveOrResize(first)
        precondition(adjustment.systemOverlays(sessionActive: true) == .visible)
        precondition(adjustment.resizeRequest == first)
        adjustment = .inactive // Done after moving, without a corner drag.
        precondition(adjustment.systemOverlays(sessionActive: true) == .hidden)

        let next = UUID()
        adjustment = .moveOrResize(next)
        adjustment.finishResize(first, failed: true)
        precondition(adjustment.resizeRequest == next, "Ignore late callbacks from previous adjustments")
        adjustment.finishResize(next, failed: false)
        precondition(adjustment.systemOverlays(sessionActive: true) == .hidden)
        precondition(adjustment.resizeRequest == nil)

        let denied = UUID()
        adjustment = .moveOrResize(denied)
        adjustment.finishResize(denied, failed: true)
        precondition(adjustment.resizeRequest == nil)
        precondition(adjustment.systemOverlays(sessionActive: true) == .visible)
        adjustment.finishResize(denied, failed: false)
        precondition(adjustment == .moveOnly)
        precondition(adjustment.systemOverlays(sessionActive: false) == .automatic,
                     "A closed session must override even a pending adjustment")
        adjustment = .inactive
        precondition(adjustment.systemOverlays(sessionActive: false) == .automatic)
    }
}
