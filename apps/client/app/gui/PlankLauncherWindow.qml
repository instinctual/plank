import QtQuick
import QtQuick.Controls
import LauncherScreen 1.0

ApplicationWindow {
    id: launcherWindow
    property real pageContentHeight: 0
    property bool showingBookmarkList: false
    readonly property int heightLimit: screenGeometry.heightLimit
    property var openDialogs: []
    readonly property int dialogSpace: openDialogs.reduce((height, dialog) =>
        dialog ? Math.max(height, Math.ceil(dialog.implicitHeight + 2 * dialog.verticalMargin)) : height, 0)
    readonly property int chromeHeight: (header && header.visible ? header.height : 0) +
                                        (footer && footer.visible ? footer.height : 0)
    property int assignedHeight: 0
    property int manualHeight: 0
    property real manuallySizedPageHeight: -1

    LauncherScreen { id: screenGeometry; window: launcherWindow }

    function trackDialog(dialog, shown) {
        // A native resize notification can arrive after the next dialog opens.
        if (shown) rememberManualHeight()
        const dialogs = openDialogs.filter(item => item !== dialog)
        if (shown) dialogs.push(dialog)
        openDialogs = dialogs
    }

    function fitContents() {
        if (!heightLimit || (visibility !== Window.Windowed && (visible || assignedHeight))) return
        const fit = content => Math.min(heightLimit, Math.max(minimumHeight, Math.ceil(chromeHeight + content)))
        // Keep a manually sized list underneath the dialog so dismissal restores it.
        const page = manualHeight && (showingBookmarkList || manuallySizedPageHeight === pageContentHeight)
                   ? manualHeight : fit(pageContentHeight)
        assignedHeight = Math.max(page, dialogSpace ? fit(dialogSpace) : 0)
        if (height !== assignedHeight) height = assignedHeight
    }

    function rememberManualHeight() {
        if (assignedHeight && height !== assignedHeight && visibility === Window.Windowed && !openDialogs.length) {
            manualHeight = height
            manuallySizedPageHeight = pageContentHeight
        }
    }
    onHeightChanged: rememberManualHeight()
    onPageContentHeightChanged: Qt.callLater(fitContents)
    onShowingBookmarkListChanged: Qt.callLater(fitContents)
    onDialogSpaceChanged: Qt.callLater(fitContents)
    onChromeHeightChanged: Qt.callLater(fitContents)
    onHeightLimitChanged: Qt.callLater(fitContents)
    onVisibilityChanged: if (launcherWindow.visibility === Window.Windowed) Qt.callLater(fitContents)
    Component.onCompleted: fitContents()
}
