import QtQuick
import QtQuick.Controls

Switch {
    id: control
    PlankTheme { id: theme }
    implicitWidth: 42
    implicitHeight: 32
    indicator: Rectangle {
        x: (control.width - width) / 2
        y: (control.height - height) / 2
        implicitWidth: 34; implicitHeight: 20
        radius: height / 2
        color: control.checked ? theme.accent : theme.surfaceRaised
        border.color: control.visualFocus ? theme.textPrimary : control.checked ? theme.accent : theme.border
        Rectangle {
            x: control.checked ? parent.width - width - 3 : 3
            y: 3; width: 14; height: 14; radius: 7
            color: control.checked ? theme.accentText : theme.textSecondary
        }
    }
    contentItem: null
}
