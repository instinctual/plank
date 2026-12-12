import Foundation
import CoreGraphics

/// Only width is user-selected. Derive height from the current composite, even
/// if the bookmark has changed from one monitor to two since the last session.
struct PlankWindowSize: Equatable {
    static let defaultWidth: CGFloat = 1280
    static let widths: ClosedRange<CGFloat> = 640...2560

    let bookmarkID: UUID
    let aspectRatio: CGFloat

    init(bookmarkID: UUID, pixelWidth: Int, pixelHeight: Int) {
        self.bookmarkID = bookmarkID
        aspectRatio = CGFloat(max(1, pixelWidth)) / CGFloat(max(1, pixelHeight))
    }

    private static func key(_ id: UUID) -> String {
        "plank.vision.desktopWidth.\(id.uuidString)"
    }

    static func reset(_ id: UUID, in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(id))
    }

    func preferred(in defaults: UserDefaults = .standard) -> CGSize {
        let width = CGFloat(defaults.double(forKey: Self.key(bookmarkID)))
        return size(width: width.isFinite && Self.widths.contains(width) ? width : Self.defaultWidth)
    }

    func size(width: CGFloat) -> CGSize {
        CGSize(width: width, height: width / aspectRatio)
    }

    /// System layout, restoration and our own geometry requests also produce
    /// notifications. Save only when a user resize ends or the view detaches.
    struct Gesture {
        private var lastWidth: CGFloat?

        mutating func observe(width: CGFloat, interactive: Bool, layout: PlankWindowSize,
                              defaults: UserDefaults = .standard) {
            guard interactive || lastWidth != nil else { return }
            if width.isFinite && PlankWindowSize.widths.contains(width) { lastWidth = width }
            if !interactive { finish(layout: layout, defaults: defaults) }
        }

        mutating func finish(layout: PlankWindowSize, defaults: UserDefaults = .standard) {
            guard let lastWidth else { return }
            defaults.set(Double(lastWidth), forKey: PlankWindowSize.key(layout.bookmarkID))
            self.lastWidth = nil
        }
    }
}
