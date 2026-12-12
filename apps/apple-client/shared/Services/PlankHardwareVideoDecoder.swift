import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

// Require the selected full-range planes. Asking for RGB conversion would
// apply a YUV matrix to the Linux Host's identity GBR samples.
final class PlankHardwareVideoDecoder {
    enum Outcome {
        case frame(CVPixelBuffer)
        case waiting
        /// VideoToolbox rejected the bitstream as damaged
        /// (kVTVideoDecoderBadDataErr). The decoder still works; both native
        /// statuses are kept as returned.
        case badData(decodeStatus: OSStatus, frameStatus: OSStatus)
        /// Creation, capability or any other decoder failure; see lastError.
        case unavailable
    }

    /// The bad-data outcome when every failing status is
    /// kVTVideoDecoderBadDataErr; nil for success or any other failure.
    static func badDataOutcome(decodeStatus: OSStatus, frameStatus: OSStatus) -> Outcome? {
        let failures = [decodeStatus, frameStatus].filter { $0 != noErr }
        guard !failures.isEmpty,
              failures.allSatisfy({ $0 == kVTVideoDecoderBadDataErr }) else { return nil }
        return .badData(decodeStatus: decodeStatus, frameStatus: frameStatus)
    }

    private final class Output: @unchecked Sendable {
        var status: OSStatus = noErr
        var image: CVPixelBuffer?
    }

    private let h264: Bool
    private let pixelFormat: OSType

    init(h264: Bool = false, pixelFormat: OSType = kCVPixelFormatType_444YpCbCr10BiPlanarFullRange) {
        self.h264 = h264
        self.pixelFormat = pixelFormat
    }

    private var vps: [UInt8]?
    private var sps: [UInt8]?
    private var pps: [UInt8]?
    private var format: CMVideoFormatDescription?
    private var session: VTDecompressionSession?
    private(set) var failed = false
    private(set) var lastError: String?

    deinit { if let session { VTDecompressionSessionInvalidate(session) } }

    func decode(_ bytes: UnsafeBufferPointer<UInt8>) -> Outcome {
        if failed { return .unavailable }
        guard let sampleData = Self.scan(bytes, h264: h264) else {
            return reject(.badData(decodeStatus: kVTVideoDecoderBadDataErr, frameStatus: noErr),
                          "Invalid video access unit")
        }
        var changed = false
        for (kind, range) in sampleData.parameters {
            let value = Array(bytes[range])
            switch kind {
            case 32 where value != vps: vps = value; changed = true
            case 33, 7:
                guard value != sps else { continue }
                sps = value; changed = true
            case 34, 8:
                guard value != pps else { continue }
                pps = value; changed = true
            default: break
            }
        }
        if changed, let session {
            VTDecompressionSessionInvalidate(session)
            self.session = nil
            format = nil
        }
        if session == nil && !configure() { return failed ? .unavailable : .waiting }

        guard sampleData.byteCount > 0, let format, let session else { return .waiting }
        guard let block = sampleData.makeBlock(from: bytes) else {
            return fail("Could not allocate the video sample.")
        }
        var sample: CMSampleBuffer?
        var sampleSize = [sampleData.byteCount]
        let sampleStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault, dataBuffer: block,
            formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 0, sampleTimingArray: nil,
            sampleSizeEntryCount: 1, sampleSizeArray: &sampleSize,
            sampleBufferOut: &sample
        )
        guard sampleStatus == noErr, let sample else { return fail("Sample buffer: \(sampleStatus)") }

        let output = Output()
        let status = VTDecompressionSessionDecodeFrame(
            session, sampleBuffer: sample, flags: [], infoFlagsOut: nil
        ) { callbackStatus, _, image, _, _ in
            output.status = callbackStatus
            output.image = image
        }
        VTDecompressionSessionWaitForAsynchronousFrames(session)
        guard status == noErr, output.status == noErr else {
            if let rejected = Self.badDataOutcome(decodeStatus: status, frameStatus: output.status) {
                return reject(rejected, "VideoToolbox bad data: \(status)/\(output.status)")
            }
            return fail("VideoToolbox decode: \(status)/\(output.status)")
        }
        guard let image = output.image else { return .waiting }
        let factor = pixelFormat == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange ? 2 : 1
        guard CVPixelBufferGetPixelFormatType(image) == pixelFormat,
              CVPixelBufferGetPlaneCount(image) == 2,
              CVPixelBufferGetWidthOfPlane(image, 1) * factor == CVPixelBufferGetWidth(image),
              CVPixelBufferGetHeightOfPlane(image, 1) * factor == CVPixelBufferGetHeight(image) else {
            return fail("Unexpected VideoToolbox pixel format")
        }
        return .frame(image)
    }

    private func configure() -> Bool {
        guard let sps, let pps, h264 || vps != nil else { return false }
        var newFormat: CMVideoFormatDescription?
        let status = (vps ?? []).withUnsafeBufferPointer { v in
            sps.withUnsafeBufferPointer { s in
                pps.withUnsafeBufferPointer { p in
                    if h264 {
                        return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                            allocator: kCFAllocatorDefault, parameterSetCount: 2,
                            parameterSetPointers: [s.baseAddress!, p.baseAddress!],
                            parameterSetSizes: [sps.count, pps.count], nalUnitHeaderLength: 4,
                            formatDescriptionOut: &newFormat)
                    }
                    let pointers = [v.baseAddress!, s.baseAddress!, p.baseAddress!]
                    let sizes = [v.count, sps.count, pps.count]
                    return CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                        allocator: kCFAllocatorDefault, parameterSetCount: 3,
                        parameterSetPointers: pointers, parameterSetSizes: sizes,
                        nalUnitHeaderLength: 4, extensions: nil,
                        formatDescriptionOut: &newFormat
                    )
                }
            }
        }
        guard status == noErr, let newFormat else {
            _ = fail("Format description: \(status)")
            return false
        }
        let requirements: [String: Any] = [
            kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder as String: true
        ]
        let output: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        var newSession: VTDecompressionSession?
        let createStatus = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault, formatDescription: newFormat,
            decoderSpecification: requirements as CFDictionary,
            imageBufferAttributes: output as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &newSession
        )
        guard createStatus == noErr, let newSession else {
            _ = fail("Hardware decoder creation: \(createStatus)")
            return false
        }
        format = newFormat
        session = newSession
        return true
    }

    private func fail(_ reason: String) -> Outcome {
        failed = true
        lastError = reason
        if let session { VTDecompressionSessionInvalidate(session) }
        session = nil
        return .unavailable
    }

    /// Damaged input, not a decoder fault: drop the session without marking the
    /// decoder failed. The caller rebuilds and waits for a keyframe.
    private func reject(_ outcome: Outcome, _ reason: String) -> Outcome {
        lastError = reason
        if let session { VTDecompressionSessionInvalidate(session) }
        session = nil
        format = nil
        return outcome
    }

    /// Keep only offsets into the current transport packet. Core Media owns
    /// the final contiguous sample before the receive buffer is reused.
    struct SampleData {
        var parameters: [(Int, Range<Int>)] = []
        var units: [Range<Int>] = []
        var byteCount = 0

        func makeBlock(from bytes: UnsafeBufferPointer<UInt8>) -> CMBlockBuffer? {
            var result: CMBlockBuffer?
            guard byteCount > 0, let source = bytes.baseAddress,
                  CMBlockBufferCreateWithMemoryBlock(
                    allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount,
                    blockAllocator: kCFAllocatorDefault, customBlockSource: nil,
                    offsetToData: 0, dataLength: byteCount, flags: 0,
                    blockBufferOut: &result) == noErr, let block = result,
                  CMBlockBufferAssureBlockMemory(block) == noErr else { return nil }
            var pointer: UnsafeMutablePointer<Int8>?
            var contiguous = 0
            guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: &contiguous,
                                              totalLengthOut: nil, dataPointerOut: &pointer) == noErr,
                  let pointer, contiguous >= byteCount else { return nil }
            var destination = UnsafeMutableRawPointer(pointer)
            for range in units {
                var length = UInt32(range.count).bigEndian
                withUnsafeBytes(of: &length) { destination.copyMemory(from: $0.baseAddress!, byteCount: 4) }
                destination += 4
                destination.copyMemory(from: source + range.lowerBound, byteCount: range.count)
                destination += range.count
            }
            return block
        }
    }

    static func scan(_ bytes: UnsafeBufferPointer<UInt8>, h264: Bool = false) -> SampleData? {
        var result = SampleData()
        var start = 0
        func add(until end: Int) -> Bool {
            guard start != 0, end > start else { return true }
            // Bound metadata even for a corrupt packet made of tiny NALs.
            guard end - start >= 2, result.units.count + result.parameters.count < 16384 else { return false }
            let kind = Int(h264 ? bytes[start] & 31 : (bytes[start] >> 1) & 63)
            if h264 ? (7...8).contains(kind) : (32...34).contains(kind) {
                result.parameters.append((kind, start..<end))
            } else if h264 ? (1...6).contains(kind) : (kind <= 31 || kind == 39 || kind == 40) {
                result.units.append(start..<end)
                result.byteCount += 4 + (end - start)
            }
            return true
        }
        var index = 0
        while index + 2 < bytes.count {
            guard bytes[index] == 0, bytes[index + 1] == 0 else { index += 1; continue }
            let length: Int
            if bytes[index + 2] == 1 { length = 3 }
            else if index + 3 < bytes.count, bytes[index + 2] == 0, bytes[index + 3] == 1 { length = 4 }
            else { index += 1; continue }
            guard add(until: index) else { return nil }
            index += length
            start = index
        }
        guard add(until: bytes.count) else { return nil }
        return result
    }
}

#if os(visionOS)
/// Run the actual decoder once per selected profile before requesting a
/// password. The codec-level capability flag alone cannot qualify 4:4:4.
actor PlankVisionVideoProbe {
    static let shared = PlankVisionVideoProbe()
    private var verified = Set<PlankVideoSelection>()

    func supports(_ video: PlankVideoSelection) -> Bool {
        if verified.contains(video) { return true }
        let profile = video.profile
        var length = 0
        guard let bytes = plank_vision_video_sample(video.capture.rawValue, profile.rawValue,
                                                    Int32(profile.format), &length), length > 0 else { return false }
        let decoder = PlankHardwareVideoDecoder(h264: profile == .h264, pixelFormat: profile.pixelFormat)
        guard case .frame = decoder.decode(UnsafeBufferPointer(start: bytes, count: length)) else { return false }
        verified.insert(video)
        return true
    }
}
#endif
