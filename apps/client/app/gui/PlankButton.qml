import QtQuick
import QtQuick.Controls

Button {
    id: control
    property bool primary: false
    PlankTheme { id: theme }
    topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
    leftPadding: 14
    rightPadding: 14
    topPadding: 7
    bottomPadding: 7
    font.pixelSize: 16
    implicitHeight: Math.max(38, contentItem.implicitHeight + topPadding + bottomPadding)
    contentItem: Text {
        text: control.text
        textFormat: Text.PlainText
        font.family: control.font.family
        font.pixelSize: control.font.pixelSize
        font.weight: control.primary ? Font.DemiBold : control.font.weight
        color: !control.enabled ? theme.textDisabled : control.primary ? theme.accentText :
               control.flat ? theme.detail : theme.textPrimary
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
    background: Rectangle {
        radius: theme.radiusSmall
        color: !control.enabled ? theme.surfaceRaised :
               control.down ? theme.selected :
               control.primary ? (control.hovered ? theme.actionHover : theme.action) :
               control.flat ? (control.hovered ? theme.surfaceHover : "transparent") :
               control.hovered ? theme.controlHover : theme.control
        border.color: control.visualFocus ? theme.focus :
                      control.flat && !control.primary ? "transparent" : theme.line
    }
}
