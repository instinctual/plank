import Foundation

/// The name follows the hostname until the user edits it. A saved name is
/// always explicit, even if it happens to match the original suggestion.
struct PlankBookmarkDraft {
    let isNew: Bool
    var host: HostBookmark
    var port: String
    private var nameEdited = false

    init(_ bookmark: HostBookmark? = nil, defaultSize: SpatialDisplaySize = .standard) {
        isNew = bookmark == nil
        host = bookmark ?? HostBookmark(name: "", address: "", spatialDisplaySize: defaultSize)
        port = String(host.port)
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
        var result = host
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
