/// The main actor owns this state and the newest decoded picture. Replace
/// pending pictures while Metal is busy. Never queue every frame on dispatch.
struct PlankPresentation {
    enum Result: Equatable, Sendable {
        case presented, unavailable, missed
    }
    enum Action: Equatable { case ignore, next, retry, fail }

    private(set) var newest: UInt64 = 0
    private var submitted: UInt64?
    private var drawing: UInt64?
    private var failures = 0
    private var failed = false
    private var retryID: UInt64?

    mutating func offer() { newest &+= 1 }

    mutating func take() -> UInt64? {
        guard !failed, retryID == nil, drawing == nil, newest != 0, submitted != newest else { return nil }
        submitted = newest
        drawing = newest
        return newest
    }

    mutating func invalidate() {
        // Keep IDs unique across layout changes and session boundaries.
        newest &+= 1
        drawing = nil
        submitted = nil
        failures = 0
        failed = false
        retryID = nil
    }

    mutating func retry(id: UInt64) {
        guard retryID == id else { return }
        retryID = nil
    }

    mutating func finish(id: UInt64, result: Result) -> Action {
        guard drawing == id else { return .ignore }
        drawing = nil
        if result == .presented {
            failures = 0
            return .next
        }
        failures += 1
        if result == .unavailable || failures >= 4 {
            failed = true
            return .fail
        }
        submitted = nil
        retryID = id
        return .retry
    }
}
