import QtQuick 2.0
import QtQuick.Controls 2.2

Menu {
    id: control

    PlankTheme {
        id: theme
    }

    padding: 6

    background: Rectangle {
        implicitWidth: 220
        color: theme.surfaceRaised
        radius: theme.radiusMedium
        border.width: 1
        border.color: theme.border
    }

    onOpened: {
        for (let i = 0; i < count; ++i) {
            const item = itemAt(i)
            if (item.visible && item.enabled) {
                currentIndex = i
                item.forceActiveFocus(Qt.PopupFocusReason)
                break
            }
        }
    }
}
