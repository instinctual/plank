import QtQuick 2.9
import QtQuick.Controls 2.2

ComboBox {
    id: control
    property bool fixedValue: false
    enabled: !fixedValue

    PlankTheme {
        id: theme
    }

    font.pixelSize: 15
    leftPadding: 12
    rightPadding: fixedValue ? leftPadding : 34
    implicitHeight: 39

    contentItem: Text {
        text: control.displayText
        textFormat: Text.PlainText
        color: control.enabled || control.fixedValue ? theme.textPrimary : theme.textDisabled
        font: control.font
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }

    indicator: Canvas {
        visible: !control.fixedValue
        width: 10
        height: 6
        x: control.width - control.rightPadding + 6
        anchors.verticalCenter: parent.verticalCenter
        contextType: "2d"

        onPaint: {
            if (!available) return
            const painter = getContext("2d")
            if (!painter) return
            painter.reset()
            painter.moveTo(1, 1)
            painter.lineTo(width / 2, height - 1)
            painter.lineTo(width - 1, 1)
            painter.lineWidth = 1.5
            painter.strokeStyle = control.enabled ? theme.textSecondary : theme.textDisabled
            painter.stroke()
        }
    }

    background: Rectangle {
        color: control.down ? theme.surfacePressed : theme.field
        radius: theme.radiusSmall
        border.width: 1
        border.color: control.visualFocus ? theme.focus : theme.border
    }
}
