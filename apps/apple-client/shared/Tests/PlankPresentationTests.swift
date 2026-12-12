@main
struct PlankPresentationTests {
    static func main() {
        var state = PlankPresentation()
        precondition(state.take() == nil)
        state.offer()
        let first = state.take()!
        for _ in 1...60 {
            state.offer()
            precondition(state.take() == nil)
        }
        precondition(state.finish(id: first, result: .presented) == .next)
        let latest = state.take()!
        precondition(latest == first + 60)
        precondition(state.finish(id: latest, result: .presented) == .next)
        precondition(state.take() == nil, "layout does not redraw an unchanged frame")
        state.offer()
        let missed = state.take()!
        precondition(state.finish(id: missed, result: .missed) == .retry)
        precondition(state.take() == nil, "a retry must wait")
        state.retry(id: missed)
        precondition(state.take() == missed, "a still frame can retry")
        precondition(state.finish(id: missed, result: .presented) == .next)
        for attempt in 1...4 {
            state.offer()
            let id = state.take()!
            let result = state.finish(id: id, result: .missed)
            precondition(result == (attempt == 4 ? .fail : .retry))
            state.retry(id: id)
        }
        state.offer()
        precondition(state.take() == nil)
        state.invalidate()
        state.offer()
        let cancelled = state.take()!
        state.invalidate()
        state.offer()
        let fresh = state.take()!
        precondition(state.finish(id: cancelled, result: .unavailable) == .ignore)
        precondition(state.finish(id: fresh, result: .unavailable) == .fail)
        print("Apple presentation coalescing, idle redraw, failure and teardown passed.")
    }
}
