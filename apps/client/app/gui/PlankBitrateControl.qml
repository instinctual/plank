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
    spacing: 5
    PlankTheme { id: theme }
    RowLayout {
        Layout.fillWidth: true
        Label { text: qsTr("Startup encoder target"); font.weight: Font.DemiBold; Layout.fillWidth: true }
        SpinBox {
            id: entry
            objectName: "bookmarkBitrateEntry"
            editable: true
            from: rate.from; to: rate.to; stepSize: rate.stepSize
            value: Math.round(rate.value)
            validator: DoubleValidator { bottom: entry.from / 1000; top: entry.to / 1000; decimals: 1; locale: entry.locale.name }
            textFromValue: (kbps, locale) => (kbps / 1000).toLocaleString(locale, "f", kbps % 1000 ? 1 : 0)
            valueFromText: (text, locale) => {
                const mbps = Number.fromLocaleString(locale, text)
                return Number.isFinite(mbps) ? Math.round(mbps * 1000 / stepSize) * stepSize : value
            }
            Accessible.name: qsTr("Startup encoder target in Mbps")
            onValueModified: { slider.value = value; rate.moved() }
        }
        Label { text: qsTr("Mbps"); color: theme.textSecondary; font.pixelSize: 12 }
    }
    Slider {
        id: slider
        Layout.fillWidth: true
        snapMode: Slider.SnapAlways
        Accessible.name: entry.Accessible.name
        onMoved: rate.moved()
    }
    RowLayout {
        Layout.fillWidth: true
        Label { text: qsTr("%1 Mbps").arg(rate.from / 1000); font.pixelSize: 11; color: theme.textSecondary }
        Item { Layout.fillWidth: true }
        Label { text: qsTr("%1 Mbps").arg(rate.to / 1000); font.pixelSize: 11; color: theme.textSecondary }
    }
}
