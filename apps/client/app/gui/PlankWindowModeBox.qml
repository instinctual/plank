import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SystemProperties 1.0

ColumnLayout {
    id: root
    property bool startWindowed: false
    visible: SystemProperties.hasDesktopEnvironment

    Label {
        id: label
        text: qsTr("Window Mode")
        font.bold: true
    }
    PlankSegmented {
        objectName: "windowModeChoice"
        Layout.fillWidth: true
        Accessible.name: label.text
        enabled: !SystemProperties.rendererAlwaysFullScreen
        model: [qsTr("Borderless"), qsTr("Windowed")]
        currentIndex: root.startWindowed ? 1 : 0
        onActivated: index => root.startWindowed = index === 1
    }
}
