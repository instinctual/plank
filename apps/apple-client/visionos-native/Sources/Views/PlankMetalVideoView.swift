import CoreGraphics
import CoreVideo
import Metal
import QuartzCore
import UIKit

// One decoded bi-planar image is mapped directly to two Metal textures. The Host
// supplies either identity GBR (Linux) or full-range BT.709 (Mac).
final class PlankMetalVideoView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }
    private var latestBuffer: CVPixelBuffer?
    private var videoFrameID: UInt64?
    private var bt709 = false
    private var presentation = PlankPresentation()
    var onFailure: ((String) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        isUserInteractionEnabled = false
        metalLayer.device = PlankMetalDevice.shared.device
        metalLayer.pixelFormat = .rgba16Float
        metalLayer.framebufferOnly = true
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.backgroundColor = UIColor.black.cgColor
        metalLayer.contentsScale = contentScaleFactor
        NotificationCenter.default.addObserver(self, selector: #selector(resume(_:)),
            name: UIScene.didActivateNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func clear() {
        guard latestBuffer != nil else { return }
        presentation.invalidate()
        latestBuffer = nil
    }

    func display(_ buffer: CVPixelBuffer, bt709: Bool = false, frameID: UInt64? = nil) {
        self.bt709 = bt709
        latestBuffer = buffer
        videoFrameID = frameID
        presentation.offer()
        drawLatest()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        drawLatest()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { presentation.invalidate() }
        else { drawLatest() }
    }

    @objc private func resume(_ note: Notification) {
        guard let scene = note.object as? UIScene, scene === window?.windowScene else { return }
        presentation.offer()
        drawLatest()
    }

    private var visible: Bool {
        guard let scene = window?.windowScene else { return false }
        return !isHidden && bounds.width > 0 && bounds.height > 0 &&
            scene.activationState != .background && scene.activationState != .unattached
    }

    private func drawLatest() {
        guard let buffer = latestBuffer, visible, let id = presentation.take() else { return }
        // The drawable tracks source pixels, not the spatial window's point size.
        let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
        if metalLayer.drawableSize != size { metalLayer.drawableSize = size }
        let request = PlankMetalRequest(layer: metalLayer, buffer: buffer, id: videoFrameID ?? id, bt709: bt709)
        PlankMetalRenderer.worker.async { [weak self] in
            autoreleasepool {
                PlankMetalRenderer.shared.render(request) { [weak self] result in
                    DispatchQueue.main.async { [weak self] in self?.finished(id: id, result: result) }
                }
            }
        }
    }

    private func finished(id: UInt64, result: PlankPresentation.Result) {
        switch presentation.finish(id: id, result: result) {
        case .ignore: break
        case .next: drawLatest()
        case .retry:
            // A single missed drawable during resize is normal. Also retry
            // a still picture when no further frames are expected.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(100)) { [weak self] in
                self?.presentation.retry(id: id)
                self?.drawLatest()
            }
        case .fail:
            guard visible else { presentation.invalidate(); return }
            onFailure?(result == .unavailable
                ? "Metal could not prepare the video renderer."
                : "Metal could not display the desktop after several attempts.")
        }
    }
}

// Only the render queue acquires drawables. The view retains ownership of
// UIKit and layer geometry. The immutable buffer and layer outlive submission.
private struct PlankMetalRequest: @unchecked Sendable {
    let layer: CAMetalLayer
    let buffer: CVPixelBuffer
    let id: UInt64
    let bt709: Bool
}

private final class PlankMetalDevice: @unchecked Sendable {
    static let shared = PlankMetalDevice()
    let device = MTLCreateSystemDefaultDevice()
}

private final class PlankMetalRenderer: @unchecked Sendable {
    static let worker = DispatchQueue(label: "plank.vision.metal", qos: .userInteractive)
    static let shared = PlankMetalRenderer()
    private let queue: MTLCommandQueue?
    private let cache: CVMetalTextureCache?
    private let pipeline: MTLRenderPipelineState?

    private final class FrameLease: @unchecked Sendable {
        let buffer: CVPixelBuffer
        let green: CVMetalTexture
        let blueRed: CVMetalTexture

        init(buffer: CVPixelBuffer, green: CVMetalTexture, blueRed: CVMetalTexture) {
            self.buffer = buffer
            self.green = green
            self.blueRed = blueRed
        }
    }

    private init() {
        let device = PlankMetalDevice.shared.device
        queue = device?.makeCommandQueue()
        var newCache: CVMetalTextureCache?
        if let device {
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &newCache)
        }
        cache = newCache

        let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct Vertex { float4 position [[position]]; float2 uv; };
        vertex Vertex plankVertex(const device float4 *data [[buffer(0)]], uint id [[vertex_id]]) {
            Vertex out;
            out.position = float4(data[id].xy, 0, 1);
            out.uv = data[id].zw;
            return out;
        }
        constexpr sampler pixelSampler(coord::normalized, address::clamp_to_edge, filter::linear);
        fragment float4 plankVideoColor(Vertex input [[stage_in]],
                texture2d<float> greenPlane [[texture(0)]],
                texture2d<float> blueRedPlane [[texture(1)]],
                constant uint &mode [[buffer(0)]]) {
            float green = greenPlane.sample(pixelSampler, input.uv).r;
            float2 blueRed = blueRedPlane.sample(pixelSampler, input.uv).rg;
            // Eight-bit planes use the full UNORM range. The ten-bit
            // planes are left aligned. Normalized UVs also handle 4:2:0.
            float scale = mode == 2 ? 1.0 : 65535.0 / 65472.0;
            if (mode == 1) {
                float y = green * scale;
                float2 cbcr = blueRed * scale - 512.0 / 1023.0;
                float3 rgb = float3(y + 1.5748 * cbcr.y,
                                    y - 0.187324 * cbcr.x - 0.468124 * cbcr.y,
                                    y + 1.8556 * cbcr.x);
                return float4(saturate(rgb), 1.0);
            }
            return float4(saturate(blueRed.y * scale),
                          saturate(green * scale),
                          saturate(blueRed.x * scale), 1.0);
        }
        """
        if let device,
           let library = try? device.makeLibrary(source: source, options: nil),
           let vertex = library.makeFunction(name: "plankVertex"),
           let fragment = library.makeFunction(name: "plankVideoColor") {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.colorAttachments[0].pixelFormat = .rgba16Float
            pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
        } else {
            pipeline = nil
        }
    }

    func render(_ request: PlankMetalRequest,
                completion: @escaping @Sendable (PlankPresentation.Result) -> Void) {
        guard let queue, let cache, let pipeline else { completion(.unavailable); return }
        let metalLayer = request.layer
        let buffer = request.buffer
        let eightBit = CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_444YpCbCr8BiPlanarFullRange
        var green: CVMetalTexture?
        var blueRed: CVMetalTexture?
        let greenStatus = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, buffer, nil, eightBit ? .r8Unorm : .r16Unorm,
            CVPixelBufferGetWidthOfPlane(buffer, 0),
            CVPixelBufferGetHeightOfPlane(buffer, 0), 0, &green
        )
        let blueRedStatus = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, cache, buffer, nil, eightBit ? .rg8Unorm : .rg16Unorm,
            CVPixelBufferGetWidthOfPlane(buffer, 1),
            CVPixelBufferGetHeightOfPlane(buffer, 1), 1, &blueRed
        )
        guard greenStatus == kCVReturnSuccess, blueRedStatus == kCVReturnSuccess,
              let green, let blueRed,
              let greenTexture = CVMetalTextureGetTexture(green),
              let blueRedTexture = CVMetalTextureGetTexture(blueRed) else { completion(.missed); return }
        // Only the render queue waits for a drawable.
        let drawableStart = DispatchTime.now().uptimeNanoseconds
        let nextDrawable = metalLayer.nextDrawable()
        PlankTimingCapture.shared.drawableAcquired(
            drawableWaitNanos: DispatchTime.now().uptimeNanoseconds - drawableStart,
            gotDrawable: nextDrawable != nil,
            background: false
        )
        guard let drawable = nextDrawable,
              let command = queue.makeCommandBuffer() else { completion(.missed); return }

        var vertices: [SIMD4<Float>] = [
            SIMD4(-1,  1, 0, 0),
            SIMD4(-1, -1, 0, 1),
            SIMD4( 1,  1, 1, 0),
            SIMD4( 1, -1, 1, 1)
        ]
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { completion(.missed); return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBytes(&vertices, length: MemoryLayout<SIMD4<Float>>.stride * 4, index: 0)
        var mode: UInt32 = request.bt709 ? 1 : (eightBit ? 2 : 0)
        encoder.setFragmentBytes(&mode, length: MemoryLayout<UInt32>.size, index: 0)
        encoder.setFragmentTexture(greenTexture, index: 0)
        encoder.setFragmentTexture(blueRedTexture, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        let lease = FrameLease(buffer: buffer, green: green, blueRed: blueRed)
        let submittedFrameID = request.id
        let captureTiming = PlankTimingCapture.shared.submitted()
        command.addCompletedHandler { buffer in
            withExtendedLifetime(lease) {}
            PlankTimingCapture.shared.gpuCompleted(
                seconds: captureTiming ? buffer.gpuEndTime - buffer.gpuStartTime : nil,
                succeeded: buffer.status == .completed,
                frameID: submittedFrameID, drawStartedAt: drawableStart
            )
            completion(buffer.status == .completed ? .presented : .missed)
        }
        // The simulator Metal SDK omits presentation callbacks. Do not invent
        // scanout timing from GPU completion; retain real-device measurements.
#if !targetEnvironment(simulator)
        if captureTiming {
            drawable.addPresentedHandler { shown in
                PlankTimingCapture.shared.presented(frameID: submittedFrameID, time: shown.presentedTime)
            }
        }
#endif
        command.present(drawable)
        command.commit()
    }
}
