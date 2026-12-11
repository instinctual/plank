import QtQuick
import QtQuick.Controls
import LauncherScreen 1.0

ApplicationWindow {
    id: launcherWindow
    property int defaultWindowHeight: 0
    property real pageContentHeight: 0
    readonly property int heightLimit: screenGeometry.heightLimit
    readonly property int chromeHeight: (header && header.visible ? header.height : 0) +
                                        (footer && footer.visible ? footer.height : 0)
    property int assignedHeight: 0
    property bool manuallySized: false
    property bool initialSizeConfirmed: false

    LauncherScreen {
        id: screenGeometry
        window: launcherWindow
        onWindowExposed: {
            if (!launcherWindow.initialSizeConfirmed && launcherWindow.visibility === Window.Windowed) {
                // Accept the first window-system configure before respecting manual resizes.
                launcherWindow.fitContents()
                launcherWindow.initialSizeConfirmed = true
            }
        }
    }

    function fitContents() {
        if (!heightLimit || (!defaultWindowHeight && !pageContentHeight) || (visibility !== Window.Windowed && (visible || assignedHeight))) return
        detectManualResize()
        if (manuallySized) return
        assignedHeight = Math.min(heightLimit, Math.max(minimumHeight, defaultWindowHeight, Math.ceil(chromeHeight + pageContentHeight)))
        height = assignedHeight
    }

    function detectManualResize() {
        if (initialSizeConfirmed && assignedHeight && height !== assignedHeight && visibility === Window.Windowed)
            manuallySized = true
    }
    onHeightChanged: detectManualResize()
    onDefaultWindowHeightChanged: Qt.callLater(fitContents)
    onPageContentHeightChanged: Qt.callLater(fitContents)
    onChromeHeightChanged: Qt.callLater(fitContents)
    onHeightLimitChanged: Qt.callLater(fitContents)
    onVisibilityChanged: if (launcherWindow.visibility === Window.Windowed) Qt.callLater(fitContents)
    Component.onCompleted: fitContents()
}
