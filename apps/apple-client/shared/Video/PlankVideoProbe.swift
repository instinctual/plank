import Foundation

/// Run the actual decoder once per selected profile before requesting a
/// password. The codec-level capability flag alone cannot qualify 4:4:4.
actor PlankVideoProbe {
    static let shared = PlankVideoProbe()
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
