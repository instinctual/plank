import QtQuick
import QtQuick.Controls

GroupBox {
    id: control
    property string symbol: ""
    property bool compact: false

    PlankTheme { id: theme }
    padding: 0
    topPadding: label.implicitHeight
    implicitHeight: topPadding + implicitContentHeight
    background: null
    label: Item {
        width: control.availableWidth
        implicitHeight: Math.max(23, heading.implicitHeight) + (control.compact ? 9 : 13)
        implicitWidth: heading.x + heading.implicitWidth
        Image {
            id: glyph
            visible: !!control.symbol
            y: 1
            width: 21; height: 21
            sourceSize: Qt.size(42, 42)
            source: control.symbol ? "../res/interface/" + control.symbol + ".svg" : ""
        }
        Label {
            id: heading
            x: glyph.visible ? 29 : 0
            width: Math.max(0, parent.width - x)
            text: control.title
            font.pixelSize: 18
            font.weight: Font.Bold
            color: theme.textPrimary
            wrapMode: Text.Wrap
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: theme.hairline
        }
    }
}
