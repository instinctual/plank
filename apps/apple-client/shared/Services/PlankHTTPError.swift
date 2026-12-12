import Foundation

enum PlankHTTPError: LocalizedError, Sendable {
    case signInRequired
    case invalidAddress
    case invalidCertificate
    case invalidResponse(String)
    case rejected(Int, String)

    var errorDescription: String? {
        switch self {
        case .signInRequired: return "The Host needs a new sign-in. Open your bookmarks to continue."
        case .invalidAddress:
            return "The workstation address is invalid."
        case .invalidCertificate:
            return "The workstation did not present a valid PLANK certificate."
        case let .invalidResponse(message):
            return message
        case let .rejected(code, message):
            return message.isEmpty ? "The Host rejected the request (\(code))." : message
        }
    }
}
