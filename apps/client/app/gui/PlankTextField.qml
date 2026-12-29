import QtQuick 2.9
import QtQuick.Controls 2.2

TextField {
    id: control

    PlankTheme {
        id: theme
    }

    leftPadding: 12
    rightPadding: 12
    implicitHeight: 39
    font.pixelSize: 16
    color: theme.textPrimary
    placeholderTextColor: theme.textDisabled
    selectionColor: theme.action
    selectedTextColor: theme.accentText

    background: Rectangle {
        color: theme.field
        radius: theme.radiusSmall
        border.width: 1
        border.color: control.activeFocus ? theme.focus : theme.border
    }
}
