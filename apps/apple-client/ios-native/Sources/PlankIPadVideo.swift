import UIKit
import CoreVideo

final class PlankIPadVideoView: UIView {
    private var dimensions: PlankFrameDimensions?
    private var cursor: PlankRemoteCursor?
    private let cursorOverlay = PlankCursorOverlay()
    private let viewportClip = UIView(frame:.zero)
    private let metalVideo = PlankMetalVideoView(frame: .zero)
    var onVideoFailure: ((String) -> Void)? {
        didSet { metalVideo.onFailure = onVideoFailure }
    }
    private var suppliedViewport: PlankIPadViewport?
    private var ownsViewport = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
        isUserInteractionEnabled = false
        viewportClip.isUserInteractionEnabled = false
        viewportClip.clipsToBounds = true
        addSubview(viewportClip)
        viewportClip.addSubview(metalVideo)
        metalVideo.isHidden = true
        cursorOverlay.attach(to: viewportClip.layer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Input owns this immutable transform. A local crop changes neither the
    /// UIKit drawing surface nor the retained decoded source frame.
    func setViewport(_ viewport: PlankIPadViewport?) {
        ownsViewport = true
        suppliedViewport = viewport
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutVideo()
        layoutCursor()
        CATransaction.commit()
    }
    private var viewport: PlankIPadViewport? {
        guard let dimensions else { return nil }
        if ownsViewport {
            guard let suppliedViewport,
                  suppliedViewport.width == dimensions.width,
                  suppliedViewport.height == dimensions.height else { return nil }
            return suppliedViewport
        }
        // Standalone presentation retains Fit; the desktop supplies exactly
        // the same viewport used by its inverse input mapping.
        return PlankIPadViewport(bounds:bounds,width:dimensions.width,height:dimensions.height)
    }

    func display(_ frame: PlankRenderedFrame?) {
        guard let frame else {
            metalVideo.isHidden = true
            metalVideo.clear()
            dimensions = nil
            cursorOverlay.hide()
            viewportClip.isHidden = true
            return
        }
        dimensions = PlankFrameDimensions(width: frame.width, height: frame.height)
        layoutVideo()
        metalVideo.isHidden = false
        metalVideo.display(frame)
        layoutCursor()
    }

    func displayCursor(_ cursor: PlankRemoteCursor?) {
        self.cursor = cursor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutCursor()
        CATransaction.commit()
    }

    func displayCursorShape(_ shape: PlankRemoteCursorShape?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cursorOverlay.setShape(shape)
        layoutCursor()
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutVideo()
        layoutCursor()
        CATransaction.commit()
    }

    private func layoutVideo() {
        guard let viewport else {
            viewportClip.isHidden = true
            return
        }
        viewportClip.isHidden = false
        viewportClip.frame = viewport.rect
        let frame = viewport.fullImageFrame.offsetBy(dx:-viewport.rect.minX,dy:-viewport.rect.minY)
        metalVideo.frame = frame
    }

    private func layoutCursor() {
        guard let dimensions, let cursor, let viewport,
              dimensions.width == cursor.frameWidth,
              dimensions.height == cursor.frameHeight,
              let point = viewport.point(x:cursor.x,y:cursor.y) else {
            cursorOverlay.hide()
            return
        }
        let scale = viewport.fullImageFrame.width / CGFloat(dimensions.width)
        let pointer = CGPoint(x:point.x-viewport.rect.minX,y:point.y-viewport.rect.minY)
        cursorOverlay.place(at: pointer, scale: scale)
    }
}
