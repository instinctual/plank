import QtQuick
import QtQuick.Controls

Dialog {
    id: dialog
    property int verticalMargin: 10
    readonly property var ownerWindow: ApplicationWindow.window
    parent: ApplicationWindow.contentItem
    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)
    height: {
        let space = parent ? parent.height : 0
        if (ownerWindow && ownerWindow.heightLimit)
            space = Math.min(space, ownerWindow.heightLimit - ownerWindow.chromeHeight)
        return Math.max(0, Math.min(implicitHeight, space - 2 * verticalMargin))
    }
    onVisibleChanged: {
        if (ownerWindow && ownerWindow.trackDialog) ownerWindow.trackDialog(dialog, visible)
    }
    Component.onDestruction: {
        if (visible && ownerWindow && ownerWindow.trackDialog) ownerWindow.trackDialog(dialog, false)
    }
}
