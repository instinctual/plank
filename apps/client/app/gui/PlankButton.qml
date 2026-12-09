import QtQuick
import QtQuick.Controls

Button {
    id: control
    property bool primary: false
    PlankTheme { id: theme }
    leftPadding: 14
    rightPadding: 14
    topPadding: 7
    bottomPadding: 7
    implicitHeight: Math.max(35, contentItem.implicitHeight + topPadding + bottomPadding)
    contentItem: Text {
        text: control.text
        textFormat: Text.PlainText
        font: control.font
        color: !control.enabled ? theme.textDisabled : control.primary ? theme.onAccent : theme.textPrimary
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
    background: Rectangle {
        radius: theme.radiusMedium
        color: control.primary && control.enabled ? (control.hovered ? Qt.lighter(theme.accent, 1.07) : theme.accent) :
               (control.hovered && control.enabled ? theme.surfaceHover : theme.surfaceRaised)
        border.color: control.visualFocus ? theme.textPrimary : control.primary && control.enabled ? theme.accent : theme.border
    }
}
