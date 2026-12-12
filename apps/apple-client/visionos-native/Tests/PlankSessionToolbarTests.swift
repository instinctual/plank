import Foundation

@main
struct PlankSessionToolbarTests {
    static func main() {
        testRenderedFrames()
        var toolbar = PlankSessionToolbar()
        precondition(!toolbar.expanded && !toolbar.autoHides && !toolbar.pinned)
        toolbar.show(.target)
        precondition(toolbar.panel == nil)
        toolbar.reveal()
        precondition(toolbar.expanded && toolbar.autoHides)
        toolbar.show(.performance)
        toolbar.hideIfIdle()
        precondition(toolbar.expanded && !toolbar.autoHides && toolbar.panel == .performance)
        precondition(toolbar.openPerformanceWindow(sessionActive: true))
        precondition(toolbar.autoHides && toolbar.panel == nil)
        precondition(!toolbar.openPerformanceWindow(sessionActive: true))
        toolbar.show(.performance)
        precondition(!toolbar.openPerformanceWindow(sessionActive: false))
        precondition(toolbar.panel == nil)
        toolbar.show(.video)
        precondition(!toolbar.openPerformanceWindow(sessionActive: true))
        toolbar.dismiss(.performance)
        precondition(toolbar.panel == .video)
        toolbar.show(.video)
        toolbar.hideIfIdle()
        precondition(!toolbar.expanded && toolbar.panel == nil)
        toolbar.reveal()
        toolbar.togglePin()
        toolbar.hideIfIdle()
        precondition(toolbar.pinned && toolbar.expanded && toolbar.panel == nil)
        toolbar.show(.performance)
        precondition(toolbar.openPerformanceWindow(sessionActive: true))
        precondition(toolbar.pinned && toolbar.expanded && toolbar.panel == nil)
        toolbar.show(.audio)
        toolbar.dismiss(.audio)
        toolbar.hideIfIdle()
        precondition(toolbar.expanded && toolbar.panel == nil)
        toolbar.show(.pen)
        toolbar.restore(pinned: true)
        precondition(toolbar.panel == nil && toolbar.expanded)
        toolbar.togglePin()
        precondition(!toolbar.pinned && !toolbar.expanded)
        var blank = PlankToolbarReadings()
        precondition(blank.beforeText == "—" && blank.afterText == "—" && blank.fpsText == "—")
        blank.rttMilliseconds = 1000
        precondition(blank.rttText == ">999 ms")
        blank.rttMilliseconds = 18
        blank.lossBefore = 0.12
        blank.lossAfter = 0
        precondition(blank.rttText == "18 ms" && blank.beforeText == "0.120%" && blank.afterText == "0.000%")
        print("Vision toolbar reveal, pin, dismissal, idle, background and readings passed.")
    }

    static func testRenderedFrames() {
        let timing = PlankTimingCapture()
        timing.beginSession("first")
        precondition(!timing.submitted())
        let start = DispatchTime.now().uptimeNanoseconds
        func complete(_ id: UInt64, succeeded: Bool = true) {
            timing.gpuCompleted(seconds: 0.002, succeeded: succeeded, frameID: id, drawStartedAt: start)
        }
        // Metal may supply no usable presentation timestamps while video renders.
        for id in UInt64(0)..<60 {
            complete(id)
            timing.presented(frameID: id, time: 0)
        }
        precondition(timing.renderedCount == 60)
        timing.setEnabled(true)
        precondition(timing.submitted())
        complete(59)
        complete(60, succeeded: false)
        timing.presented(frameID: 59, time: 1)
        precondition(timing.renderedCount == 60)
        complete(60)
        complete(59) // Delayed completion on a second output.
        timing.setEnabled(false)
        precondition(!timing.submitted())
        precondition(timing.renderedCount == 61)
        timing.beginSession("second")
        complete(61)
        precondition(timing.renderedCount == 0)
        timing.gpuCompleted(seconds: nil, succeeded: true, frameID: 0,
                            drawStartedAt: DispatchTime.now().uptimeNanoseconds)
        precondition(timing.renderedCount == 1)
    }
}
