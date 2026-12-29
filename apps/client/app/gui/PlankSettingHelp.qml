import QtQuick
import QtQuick.Controls

ToolTip {
    id: tip
    PlankTheme { id: theme }
    delay: 650
    timeout: 12000
    width: Math.min(410, (ApplicationWindow.window?.width ?? 550) - 40)
    padding: 12
    contentItem: Text {
        text: tip.text
        textFormat: Text.PlainText
        font.pixelSize: 15
        color: theme.textPrimary
        wrapMode: Text.Wrap
    }
    background: Rectangle {
        color: theme.chrome
        border.color: theme.outline
        radius: theme.radiusSmall
    }
}
