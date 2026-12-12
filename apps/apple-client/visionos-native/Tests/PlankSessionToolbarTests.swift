import Foundation

@main
struct PlankSessionToolbarTests {
    static func main() {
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
}
