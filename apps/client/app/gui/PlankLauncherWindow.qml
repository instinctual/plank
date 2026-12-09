import QtQuick
import QtQuick.Controls
import LauncherScreen 1.0

ApplicationWindow {
    id: launcherWindow
    property real pageContentHeight: 0
    readonly property int heightLimit: screenGeometry.heightLimit
    readonly property int chromeHeight: (header && header.visible ? header.height : 0) +
                                        (footer && footer.visible ? footer.height : 0)
    property int assignedHeight: 0
    property bool manuallySized: false

    LauncherScreen { id: screenGeometry; window: launcherWindow }

    function fitContents() {
        if (!heightLimit || !pageContentHeight || (visibility !== Window.Windowed && (visible || assignedHeight))) return
        if (assignedHeight && height !== assignedHeight) manuallySized = true
        if (manuallySized) return
        assignedHeight = Math.min(heightLimit, Math.max(minimumHeight, Math.ceil(chromeHeight + pageContentHeight)))
        height = assignedHeight
    }

    onHeightChanged: {
        if (assignedHeight && height !== assignedHeight && visibility === Window.Windowed) manuallySized = true
    }
    onPageContentHeightChanged: Qt.callLater(fitContents)
    onChromeHeightChanged: Qt.callLater(fitContents)
    onHeightLimitChanged: Qt.callLater(fitContents)
    onVisibilityChanged: if (launcherWindow.visibility === Window.Windowed) Qt.callLater(fitContents)
    Component.onCompleted: fitContents()
}
