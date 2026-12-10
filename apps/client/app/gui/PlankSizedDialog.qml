import QtQuick
import QtQuick.Controls

Dialog {
    id: dialog
    property int verticalMargin: 10
    property bool bookmarkEditor: false
    readonly property var ownerWindow: ApplicationWindow.window
    parent: ApplicationWindow.contentItem
    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)
    height: {
        let space = parent ? parent.height : 0
        if (ownerWindow && ownerWindow.heightLimit && !ownerWindow.manuallySized)
            space = Math.min(space, ownerWindow.heightLimit - ownerWindow.chromeHeight)
        if (bookmarkEditor && ownerWindow?.defaultWindowHeight > 0)
            space = Math.min(space, ownerWindow.defaultWindowHeight - ownerWindow.chromeHeight)
        const room = Math.max(0, space - 2 * verticalMargin)
        return bookmarkEditor ? room : Math.min(implicitHeight, room)
    }
}
