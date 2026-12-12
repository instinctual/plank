import Foundation

/// The name follows the hostname until the user edits it. A saved name is
/// always explicit, even if it happens to match the original suggestion.
struct PlankBookmarkDraft {
    let isNew: Bool
    var host: HostBookmark
    var port: String
    private var nameEdited = false
    var detectedMac: Bool?
    var video: PlankVideoSelection?
    var targets: [String: Int]
    var frameRateSelection: Int
    var customFrameRate: String
    var useSecondDisplay: Bool
    var secondDisplaySize: SpatialDisplaySize

    init(_ bookmark: HostBookmark? = nil, defaultSize: SpatialDisplaySize = .standard) {
        isNew = bookmark == nil
        let initial = bookmark ?? HostBookmark(name: "", address: "", spatialDisplaySize: defaultSize)
        host = initial
        port = String(host.port)
        video = host.video
        targets = host.profileTargets ?? [:]
        useSecondDisplay = host.secondDisplaySize != nil
        secondDisplaySize = host.secondDisplaySize ?? .standard
        let rate = host.streamFrameRate
        frameRateSelection = StreamFrameRate.presets.contains(rate) ? rate : 0
        customFrameRate = String(rate)
        if let profile = host.video?.profile { targets[profile.rawValue] = host.videoBitrateKbps }
    }

    var selection: PlankVideoSelection? {
        video ?? detectedMac.map { .standard(mac: $0) }
    }
    var isMac: Bool { selection?.capture == .screenCaptureKit }
    var target: Int {
        if let saved = targets[(selection?.profile ?? .nvenc10).rawValue] { return saved }
        if !isNew, host.video == nil,
           selection?.profile == nil || selection?.profile == .nvenc10 || selection?.profile == .apple444 {
            return host.videoBitrateKbps
        }
        return selection?.profile.defaultBitrate ?? StreamBitrate.defaultKbps
    }
    var videoProblem: String? {
        guard let parsedFrameRate else {
            return "Enter a frame rate from 1 to \(StreamFrameRate.supported.upperBound) fps."
        }
        return selection?.problem(mac: detectedMac, dimensions: desktopDimensions,
                                  dual: selectedSecondDisplay != nil, fps: parsedFrameRate)
    }
    var sources: [PlankCaptureSource] {
        PlankCaptureSource.allCases.filter { source in
            guard let detectedMac else { return true }
            return source == video?.capture || (source == .screenCaptureKit) == detectedMac
        }
    }
    var parsedFrameRate: Int? {
        if isMac { return 60 }
        let value = frameRateSelection == 0 ? Int(customFrameRate) : frameRateSelection
        guard let value, StreamFrameRate.supported.contains(value) else { return nil }
        return value
    }
    var selectedSecondDisplay: SpatialDisplaySize? {
        !isMac && useSecondDisplay ? secondDisplaySize : nil
    }
    var validCanvas: Bool {
        PlankTopology.validCanvas(first: host.spatialDisplaySize, second: selectedSecondDisplay)
    }
    var desktopDimensions: PlankFrameDimensions {
        PlankTopology.canvas(first: host.spatialDisplaySize, second: selectedSecondDisplay)
    }

    mutating func setTarget(_ value: Int) {
        let kbps = StreamBitrate.normalized(value)
        if let selection { targets[selection.profile.rawValue] = kbps }
        else {
            targets[PlankVideoProfile.nvenc10.rawValue] = kbps
            targets[PlankVideoProfile.apple444.rawValue] = kbps
        }
    }

    var name: String {
        get { isNew && !nameEdited ? suggestedName : host.name }
        set {
            nameEdited = true
            host.name = newValue
        }
    }

    var trimmedAddress: String { host.address.trimmingCharacters(in: .whitespacesAndNewlines) }
    var parsedPort: UInt16? {
        guard let value = UInt16(port), value > 0 else { return nil }
        return value
    }

    var validated: HostBookmark? {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, !trimmedAddress.isEmpty, let parsedPort else { return nil }
        guard validCanvas, videoProblem == nil, let parsedFrameRate else { return nil }
        var result = host
        result.secondDisplaySize = selectedSecondDisplay
        result.streamFrameRate = parsedFrameRate
        // A discovery hint cannot turn a label edit into a profile change.
        result.video = isNew ? selection : video
        result.videoBitrateKbps = target
        result.profileTargets = targets.isEmpty ? nil : targets
        result.name = label
        result.address = trimmedAddress
        result.port = parsedPort
        return result
    }

    private var suggestedName: String {
        // Match the desktop Client's short hostname. IP literals need a name.
        let parts = trimmedAddress.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count <= 2, let host = parts.first, !host.hasPrefix("["),
              host.wholeMatch(of: /[0-9]{1,3}(\.[0-9]{1,3}){3}/) == nil else { return "" }
        return String(host.prefix { $0 != "." })
    }
}
