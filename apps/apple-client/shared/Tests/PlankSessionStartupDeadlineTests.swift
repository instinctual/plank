import Foundation

@main @MainActor
struct PlankSessionStartupDeadlineTests {
    nonisolated static func macDisplayRetry() async throws {
        let start = ContinuousClock.now
        var instant = start
        var attempts = 0
        for delay in [1, 40] {
            instant = start
            attempts = 0
            do {
                try await PlankSessionStartupDeadline.prepareMacDisplay(
                    now: { instant },
                    pause: { instant = instant.advanced(by: .seconds(delay)) },
                    waiting: {}) { () -> Void in
                        attempts += 1
                        instant = instant.advanced(by: .seconds(10))
                        throw PlankHTTPError.rejected(503, "busy")
                    }
                fatalError("persistent 503 accepted")
            } catch PlankHTTPError.rejected(503, _) {
                precondition(attempts == (delay == 1 ? 3 : 1))
            }
        }
        var cancelledAttempts = 0
        do {
            try await PlankSessionStartupDeadline.prepareMacDisplay(
                pause: { throw CancellationError() }, waiting: {}) { () -> Void in
                    cancelledAttempts += 1
                    throw PlankHTTPError.rejected(503, "busy")
                }
            fatalError("cancelled display continued")
        } catch is CancellationError {
            precondition(cancelledAttempts == 1)
        }
        print("PASS: Mac display preparation deadline, late wake and cancellation")
    }

    static func main() async throws {
        try await macDisplayRetry()
        let start = ContinuousClock.now

        // A lingering previous session gets a short wait, not an indefinite
        // takeover or a fresh 12-second budget after every busy reply.
        let releasing = PlankSessionStartupDeadline(now: start, waitingForRelease: true)
        assert(releasing.canRetry(at: start.advanced(by: .seconds(11))))
        assert(!releasing.canRetry(at: start.advanced(by: .seconds(12))))

        // Display transitions can use the original attempt's larger budget.
        var transition = PlankSessionStartupDeadline(now: start, waitingForRelease: true)
        transition.displayTransition()
        assert(transition.canRetry(at: start.advanced(by: .seconds(44))))
        assert(!transition.canRetry(at: start.advanced(by: .seconds(45))))

        // Repeated 425 progress replies, even near expiry, must not move the
        // deadline. This reproduces the previous unbounded extension defect.
        for second in 1...90 {
            transition.displayTransition()
            assert(transition.canRetry(at: start.advanced(by: .seconds(second))) == (second < 45))
        }

        let display = PlankSessionStartupDeadline(now: start, waitingForRelease: false)
        // A display change can consume the first token before the login
        // screen opens. It must never spend the subsequent desktop step.
        for layoutChanged in [false, true] {
            var pending: PlankStartupSignIn? = .init(username: UUID().uuidString,
                password: UUID().uuidString, budget: display)
            if layoutChanged {
                _ = try PlankStartupSignIn.claim(&pending, for: .displaySetup, at: start)
                precondition(pending != nil && pending?.next == nil)
                var repeatSetup = pending
                do {
                    _ = try PlankStartupSignIn.claim(&repeatSetup, for: .displaySetup, at: start)
                    fatalError("display setup allowed a second renewal")
                } catch PlankHTTPError.signInRequired {}
            }
            var premature = pending
            do {
                _ = try PlankStartupSignIn.claim(&premature, for: .desktopHandoff, at: start)
                fatalError("unverified greeter allowed a handoff")
            } catch PlankHTTPError.signInRequired {}
            pending?.reachedGreeter()
            var late = pending
            do {
                _ = try PlankStartupSignIn.claim(&late, for: .desktopHandoff, at: display.deadline)
                fatalError("expired login allowed a handoff")
            } catch PlankHTTPError.signInRequired {}
            precondition(late == nil)
            let desktop = try PlankStartupSignIn.claim(&pending, for: .desktopHandoff,
                                                      at: start.advanced(by: .seconds(44)))
            precondition(pending == nil && desktop.budget.deadline == display.deadline)
        }
        assert(display.canRetry(at: start.advanced(by: .seconds(44))))
        assert(!display.canRetry(at: start.advanced(by: .seconds(45))))

        // A separate user-initiated retry gets its own budget.
        let retryStart = start.advanced(by: .seconds(90))
        let retry = PlankSessionStartupDeadline(now: retryStart, waitingForRelease: true)
        assert(retry.canRetry(at: retryStart))
        assert(!retry.canRetry(at: retryStart.advanced(by: .seconds(12))))
        assert(PlankSessionStartupDeadline.transient(URLError(.cannotConnectToHost)))
        assert(!PlankSessionStartupDeadline.transient(URLError(.serverCertificateUntrusted)))
        assert(!PlankSessionStartupDeadline.transient(CancellationError()))
        let expired = PlankSessionStartupDeadline(now: start.advanced(by: .seconds(-50)),
                                                  waitingForRelease: false)
        do {
            try await expired.bounded { () -> Void in fatalError("expired request started") }
            fatalError("deadline ignored")
        } catch is PlankSessionStartupDeadline.Expired {}
        do {
            try await expired.waitForReplacement { fatalError("expired greeter probed") }
            fatalError("login-screen time reset the deadline")
        } catch is PlankSessionStartupDeadline.Expired {}
        do {
            try await display.waitForReplacement { throw PlankHTTPError.invalidCertificate }
            fatalError("retried a changed certificate")
        } catch PlankHTTPError.invalidCertificate {}
        let cancelled = Task {
            try await display.waitForReplacement {
                try await Task.sleep(for: .seconds(3))
                return true
            }
        }
        cancelled.cancel()
        do {
            try await cancelled.value
            fatalError("cancelled login continued")
        } catch is CancellationError {}
        let value = try await retry.bounded { 123 }
        assert(value == 123)
        var renewals = 0
        var requests = 0
        let success: Int = try await PlankSessionStartupDeadline.resume(after: 409, pause: .zero) { _ in
            renewals += 1
        } attempt: { _ in
            requests += 1
            switch requests {
            case 1: throw PlankHTTPError.rejected(425, "transition")
            case 2: throw URLError(.networkConnectionLost)
            case 3: throw PlankHTTPError.rejected(401, "token expired")
            case 4: return nil
            default: return 42
            }
        }
        precondition(success == 42 && renewals == 1 && requests == 5)
        renewals = 0
        do {
            let _: Int = try await PlankSessionStartupDeadline.resume(after: 401, pause: .zero) { _ in
                renewals += 1
                throw PlankHTTPError.rejected(401, "login denied")
            } attempt: { _ in fatalError("retried after denial") }
            fatalError("ignored denial")
        } catch PlankHTTPError.rejected(401, _) {}
        precondition(renewals == 1)
        do {
            let _: Int = try await PlankSessionStartupDeadline.resume(after: 401, pause: .zero) { _ in
                renewals += 1
            } attempt: { _ in throw PlankHTTPError.rejected(401, "token still rejected") }
            fatalError("ignored second rejection")
        } catch PlankHTTPError.signInRequired {}
        precondition(renewals == 2)
        do {
            let _: Int = try await PlankSessionStartupDeadline.resume(after: 425, pause: .zero) { _ in
                fatalError("credentials resubmitted")
            } attempt: { _ in throw PlankHTTPError.invalidCertificate }
            fatalError("ignored identity error")
        } catch PlankHTTPError.invalidCertificate {}
        print("PASS: scripted busy, worker transition, renewal, denial and trust handling")
        print("PASS: finite session startup and display-transition retry budgets")
    }
}
