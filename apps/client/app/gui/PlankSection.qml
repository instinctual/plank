import QtQuick
import QtQuick.Controls

GroupBox {
    id: control
    PlankTheme { id: theme }
    padding: 14
    topPadding: label.implicitHeight + 20
    label: Label {
        text: control.title; color: theme.textPrimary
        font.pixelSize: 14; font.weight: Font.DemiBold
    }
    background: Rectangle {
        y: control.label.implicitHeight + 7
        height: control.height - y
        radius: theme.radiusMedium; color: theme.surface; border.color: theme.borderSubtle
    }
}
