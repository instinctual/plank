import QtQuick
import QtQuick.Controls

CheckBox {
    id: control
    PlankTheme { id: theme }
    spacing: text ? 10 : 0
    padding: 0
    font.pixelSize: 16
    implicitWidth: leftPadding + rightPadding + (text ? contentItem.implicitWidth : indicator.width)
    implicitHeight: Math.max(32, contentItem.implicitHeight)

    indicator: Rectangle {
        implicitWidth: 20
        implicitHeight: 20
        x: control.leftPadding
        y: Math.round((control.height - height) / 2)
        radius: 3
        color: control.checked ? theme.action :
               (control.hovered ? theme.surfacePressed : theme.inset)
        opacity: control.enabled ? 1 : 0.6
        border.width: control.visualFocus ? 2 : 1
        border.color: control.visualFocus ? theme.accent :
                      (control.checked ? theme.focus : theme.border)

        Text {
            anchors.centerIn: parent
            text: "✓"
            visible: control.checked
            color: theme.accentText
            font.pixelSize: 14
            font.bold: true
        }
    }

    contentItem: Text {
        leftPadding: control.text ? control.indicator.width + control.spacing : 0
        text: control.text
        textFormat: Text.PlainText
        color: control.enabled ? theme.textPrimary : theme.textDisabled
        font: control.font
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.Wrap
    }
}
