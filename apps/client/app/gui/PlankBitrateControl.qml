import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: rate
    property alias value: slider.value
    property alias from: slider.from
    property alias to: slider.to
    property alias stepSize: slider.stepSize
    signal moved()
    spacing: 7
    PlankTheme { id: theme }
    GridLayout {
        Layout.fillWidth: true
        columns: width >= 480 ? 2 : 1
        RowLayout {
            Layout.fillWidth: true
            spacing: 9
            Image {
                Layout.preferredWidth: 21; Layout.preferredHeight: 21
                sourceSize: Qt.size(42, 42)
                source: "qrc:/res/interface/sliders-horizontal.svg"
            }
            Label {
                text: qsTr("Startup encoder target")
                font.pixelSize: 18; font.weight: Font.Bold
                color: theme.textPrimary
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
        }
        RowLayout {
            spacing: 24
            PlankSpinBox {
                id: entry
                objectName: "bookmarkBitrateEntry"
                from: rate.from; to: rate.to; stepSize: rate.stepSize
                value: Math.round(rate.value)
                validator: DoubleValidator { bottom: entry.from / 1000; top: entry.to / 1000; decimals: 1; locale: entry.locale.name }
                textFromValue: (kbps, locale) => (kbps / 1000).toLocaleString(locale, "f", 1)
                valueFromText: (text, locale) => {
                    const mbps = Number.fromLocaleString(locale, text)
                    return Number.isFinite(mbps) ? Math.round(mbps * 1000 / stepSize) * stepSize : value
                }
                Accessible.name: qsTr("Startup encoder target in Mbps")
                onValueModified: { slider.value = value; rate.moved() }
            }
            Label { text: qsTr("Mbps"); color: theme.detail; font.pixelSize: 17 }
        }
    }
    Slider {
        id: slider
        Layout.fillWidth: true
        Layout.topMargin: 12
        padding: 0
        implicitHeight: 34
        snapMode: Slider.SnapAlways
        Accessible.name: entry.Accessible.name
        onMoved: rate.moved()
        background: Rectangle {
            x: slider.handle.width / 2
            y: (slider.height - height) / 2
            width: slider.width - slider.handle.width
            height: 5; radius: 2
            color: theme.track
            Rectangle {
                x: slider.mirrored ? parent.width - width : 0
                width: slider.position * parent.width
                height: parent.height; radius: 2
                color: theme.focus
            }
        }
        handle: Rectangle {
            x: slider.visualPosition * (slider.width - width)
            y: (slider.height - height) / 2
            implicitWidth: 14; implicitHeight: 14
            radius: width / 2
            color: slider.pressed ? theme.selectedText : theme.accent
            border.width: slider.visualFocus ? 2 : 0
            border.color: theme.accentText
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Label { text: qsTr("%1 Mbps").arg(rate.from / 1000); font.pixelSize: 15; color: theme.soft }
        Item { Layout.fillWidth: true }
        Label { text: qsTr("%1 Mbps").arg(rate.to / 1000); font.pixelSize: 15; color: theme.soft }
    }
}
