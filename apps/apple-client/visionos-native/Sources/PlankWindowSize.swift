import Foundation
import CoreGraphics
import SwiftUI

/// Move and resize share one explicit toolbar action. A move alone doesn't
/// produce a resize completion, so Done stays available above the window.
enum PlankWindowAdjustment: Equatable {
    case inactive
    case disconnected
    case moveOrResize(UUID)
    case moveOnly

    var resizeRequest: UUID? {
        if case let .moveOrResize(id) = self { return id }
        return nil
    }

    var isAdjusting: Bool {
        switch self {
        case .moveOrResize, .moveOnly: true
        case .inactive, .disconnected: false
        }
    }

    // The desktop scene is registered before the first connection. Reserve
    // the system bar for deliberate adjustment and a visible disconnected view.
    var systemOverlays: Visibility {
        self == .inactive ? .hidden : .visible
    }

    mutating func finishResize(_ id: UUID, failed: Bool) {
        guard resizeRequest == id else { return }
        // A denied geometry update must leave the move bar and Close available.
        self = failed ? .moveOnly : .inactive
    }
}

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

    static func forgetBookmark(_ id: UUID, in defaults: UserDefaults = .standard) {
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

        /// Only an interactive-to-idle transition completes a resize request.
        /// Geometry updates from enabling handles or restoring a window do not.
        @discardableResult
        mutating func observe(width: CGFloat, interactive: Bool, layout: PlankWindowSize,
                              defaults: UserDefaults = .standard) -> Bool {
            guard interactive || lastWidth != nil else { return false }
            if width.isFinite && PlankWindowSize.widths.contains(width) { lastWidth = width }
            guard !interactive else { return false }
            finish(layout: layout, defaults: defaults)
            return true
        }

        mutating func finish(layout: PlankWindowSize, defaults: UserDefaults = .standard) {
            guard let lastWidth else { return }
            defaults.set(Double(lastWidth), forKey: PlankWindowSize.key(layout.bookmarkID))
            self.lastWidth = nil
        }
    }
}
