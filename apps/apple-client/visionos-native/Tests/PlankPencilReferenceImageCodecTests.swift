// SPDX-License-Identifier: GPL-3.0-or-later
// Compile this source and the production codec with the production
// PlankRenderedFrame model (or its exact field-only fixture for macOS checks).
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO

@main
@MainActor
enum PlankPencilReferenceImageCodecTests {
    typealias Codec = PlankPencilReferenceImageCodec
    static var checks = 0

    static func check(_ condition: Bool, _ message: String, line: Int = #line) {
        checks += 1
        precondition(condition, "line \(line): \(message)")
    }

    static func rejects(_ expected: Codec.Failure, _ body: () throws -> Void) {
        do { try body(); check(false, "expected \(expected)") }
        catch let actual as Codec.Failure { check(String(describing: actual) == String(describing: expected), "\(actual) == \(expected)") }
        catch { check(false, "unexpected failure: \(error)") }
    }

    static func main() throws {
        try hardwareIdentityGBR()
        try completeCompositeDownscale()
        try boundsAndMalformedInput()
        try noisyFrameStaysBounded()
        print("PlankPencilReferenceImageCodecTests: \(checks) checks passed")
    }

    // Solid patches are wider than a JPEG chroma block. Test their centres,
    // including asymmetric top/bottom colours, without claiming losslessness.
    static func colour(_ x: Int, _ y: Int, width: Int, height: Int) -> SIMD3<UInt8> {
        if y < height / 2 {
            return x < width / 2 ? SIMD3(255, 0, 0) : SIMD3(0, 255, 0)
        }
        return x < width / 2 ? SIMD3(0, 0, 255) : SIMD3(64, 128, 192)
    }

    static func rgb(_ image: CGImage, x: Int, y: Int) -> SIMD3<Int> {
        guard let bytes = image.dataProvider?.data, let pointer = CFDataGetBytePtr(bytes) else {
            preconditionFailure("missing decoded bytes")
        }
        check(image.bitsPerComponent == 8 && image.bitsPerPixel == 32, "explicit SDR 8-bit output")
        let offset = y * image.bytesPerRow + x * 4
        return SIMD3(Int(pointer[offset + 2]), Int(pointer[offset + 1]), Int(pointer[offset]))
    }

    static func near(_ actual: SIMD3<Int>, _ expected: SIMD3<UInt8>, tolerance: Int = 12) {
        check(abs(actual.x - Int(expected.x)) <= tolerance &&
              abs(actual.y - Int(expected.y)) <= tolerance &&
              abs(actual.z - Int(expected.z)) <= tolerance,
              "RGB \(actual) approximates \(expected); identity channel order survives JPEG")
    }

    static func patches(_ image: CGImage) {
        for y in [image.height / 4, image.height * 3 / 4] {
            for x in [image.width / 4, image.width * 3 / 4] {
                near(rgb(image, x: x, y: y), colour(x, y, width: image.width, height: image.height))
            }
        }
        check(image.colorSpace?.name == CGColorSpace.sRGB, "decoded reference uses sRGB")
    }

    static func pixelBuffer(width: Int, height: Int, format: OSType) -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let result = CVPixelBufferCreate(kCFAllocatorDefault, width, height, format, nil, &buffer)
        check(result == kCVReturnSuccess && buffer != nil, "CoreVideo allocates actual \(format) storage")
        return buffer!
    }

    static func fixture(width: Int, height: Int,
                        sample: (Int, Int) -> SIMD3<UInt8>) -> PlankRenderedFrame {
        let buffer = pixelBuffer(width: width, height: height, format: kCVPixelFormatType_444YpCbCr10BiPlanarFullRange)
        check(CVPixelBufferGetPlaneCount(buffer) == 2, "actual xf44 has two planes")
        check(CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess, "hardware fixture lock")
        let green = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!
        let br = CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!
        let greenStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let brStride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
        check(greenStride >= width * 2 && brStride >= width * 4, "validated independent plane strides")
        for y in 0..<height {
            for x in 0..<width {
                let rgb = sample(x, y)
                func word(_ value: UInt8) -> UInt16 {
                    UInt16((Double(value) * 1023 / 255).rounded()) << 6
                }
                green.storeBytes(of: word(rgb.y).littleEndian, toByteOffset: y * greenStride + x * 2, as: UInt16.self)
                br.storeBytes(of: word(rgb.z).littleEndian, toByteOffset: y * brStride + x * 4, as: UInt16.self)
                br.storeBytes(of: word(rgb.x).littleEndian, toByteOffset: y * brStride + x * 4 + 2, as: UInt16.self)
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return PlankRenderedFrame(pixelBuffer: buffer, width: width, height: height, frameNumber: 3)
    }

    static func patchesFrame(width: Int, height: Int) -> PlankRenderedFrame {
        fixture(width: width, height: height) { x, y in colour(x, y, width: width, height: height) }
    }

    static func hardwareIdentityGBR() throws {
        let width = 100, height = 64
        let frame = patchesFrame(width: width, height: height)
        let encoded = try Codec.encode(frame)
        check(encoded.sourceWidth == width && encoded.sourceHeight == height, "source dimensions retained")
        check(encoded.encodedWidth == width && encoded.encodedHeight == height, "small source is not enlarged")
        check(encoded.jpegData.starts(with: [0xff, 0xd8]), "independent JPEG image")
        patches(try Codec.decode(encoded.jpegData, expectedWidth: width, expectedHeight: height))
        // Test both ends of the full-range signal and a neutral grey.
        for value: UInt8 in [0, 64, 255] {
            let uniform = fixture(width: width, height: height) { _, _ in SIMD3(repeating: value) }
            let image = try Codec.encode(uniform)
            near(rgb(try Codec.decode(image.jpegData, expectedWidth: width, expectedHeight: height),
                     x: 48, y: 32), SIMD3(repeating: value), tolerance: 2)
        }
        let wrongSize = PlankRenderedFrame(pixelBuffer: frame.pixelBuffer, width: width + 1,
                                           height: height, frameNumber: 4)
        rejects(.invalidSourceStorage) { _ = try Codec.encode(wrongSize) }
    }

    static func completeCompositeDownscale() throws {
        let encoded = try Codec.encode(patchesFrame(width: 2560, height: 1280))
        check(encoded.sourceWidth == 2560 && encoded.sourceHeight == 1280, "full original composite metadata")
        check(encoded.encodedWidth == 1920 && encoded.encodedHeight == 960, "aspect retained at bounded resolution")
        let image = try Codec.decode(encoded.jpegData, expectedWidth: 1920, expectedHeight: 960)
        patches(image)
        // Both far edges remain present; this catches a crop masquerading as a
        // scale, including loss of a second display in a composite.
        near(rgb(image, x: 2, y: 2), SIMD3(255, 0, 0))
        near(rgb(image, x: 1917, y: 957), SIMD3(64, 128, 192))
    }

    static func boundsAndMalformedInput() throws {
        let source = patchesFrame(width: 8, height: 8)
        for (width, height) in [(0, 1), (-1, 1), (16_385, 1), (1, 16_385), (8192, 4097), (Int.max, 1)] {
            rejects(.invalidSourceDimensions) {
                _ = try Codec.encode(PlankRenderedFrame(pixelBuffer: source.pixelBuffer, width: width,
                                                       height: height, frameNumber: 0))
            }
        }
        let unsupported = pixelBuffer(width: 8, height: 8, format: kCVPixelFormatType_32BGRA)
        rejects(.unsupportedPixelFormat) {
            _ = try Codec.encode(PlankRenderedFrame(pixelBuffer: unsupported, width: 8, height: 8, frameNumber: 0))
        }
        let valid = try Codec.encode(patchesFrame(width: 64, height: 48))
        rejects(.invalidEncodedImage) { _ = try Codec.decode(Data(), expectedWidth: 64, expectedHeight: 48) }
        rejects(.invalidEncodedImage) { _ = try Codec.decode(Data("not a JPEG".utf8), expectedWidth: 64, expectedHeight: 48) }
        rejects(.invalidEncodedImage) { _ = try Codec.decode(valid.jpegData, expectedWidth: 63, expectedHeight: 48) }
        rejects(.invalidEncodedImage) { _ = try Codec.decode(valid.jpegData, expectedWidth: 0, expectedHeight: 48) }
        rejects(.invalidEncodedImage) { _ = try Codec.decode(valid.jpegData, expectedWidth: 1921, expectedHeight: 48) }
        rejects(.invalidEncodedImage) { _ = try Codec.decode(Data(valid.jpegData.prefix(100)), expectedWidth: 64, expectedHeight: 48) }
        rejects(.invalidEncodedImage) { _ = try Codec.decode(Data(valid.jpegData.dropLast(2)), expectedWidth: 64, expectedHeight: 48) }
        rejects(.invalidEncodedImage) { _ = try Codec.decode(Data(count: Codec.maximumEncodedBytes + 1), expectedWidth: 64, expectedHeight: 48) }
        let pngBytes = NSMutableData()
        let image = try Codec.decode(valid.jpegData, expectedWidth: 64, expectedHeight: 48)
        let destination = CGImageDestinationCreateWithData(pngBytes, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, nil)
        check(CGImageDestinationFinalize(destination), "non-JPEG fixture encoded")
        rejects(.invalidEncodedImage) { _ = try Codec.decode(pngBytes as Data, expectedWidth: 64, expectedHeight: 48) }
        // Maximum dimension in a narrow source is valid and remains full width.
        let narrow = try Codec.encode(patchesFrame(width: 16_384, height: 1))
        check(narrow.encodedWidth == 1920 && narrow.encodedHeight == 1, "source dimension limit inclusive")
    }

    static func noisyFrameStaysBounded() throws {
        let width = 1920, height = 1920
        var random: UInt32 = 0x1845abcf
        func noise() -> UInt8 {
            random ^= random << 13
            random ^= random >> 17
            random ^= random << 5
            return UInt8(truncatingIfNeeded: random)
        }
        let frame = fixture(width: width, height: height) { _, _ in SIMD3(noise(), noise(), noise()) }
        let encoded = try Codec.encode(frame)
        check(encoded.jpegData.count <= Codec.maximumEncodedBytes, "worst-pattern reference obeys 2 MiB wire bound")
        check(encoded.encodedWidth == width && encoded.encodedHeight == height, "quality fallback preserves geometry")
        let image = try Codec.decode(encoded.jpegData, expectedWidth: width, expectedHeight: height)
        check(image.width == width && image.height == height, "bounded noisy JPEG is independently decodable")
    }
}
