import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: root
    property alias connectionFields: connection.fields
    property alias displayFields: displays.fields
    property alias videoFields: video.fields
    property alias usbFields: usb.fields
    property alias currentPage: tabs.currentIndex
    property bool showUsb: false
    property real formWidth: width
    spacing: 10
    function measureForms() {
        connection.measureFields()
        displays.measureFields()
        video.measureFields()
        if (showUsb) usb.measureFields()
        ensurePolished()
    }
    onShowUsbChanged: if (!showUsb && tabs.currentIndex === 3) tabs.currentIndex = 0
    PlankTheme { id: theme }
    // The popup knows its final content width even before its first frame.
    component Form: PlankFormScroll { width: root.formWidth; height: parent.height }
    component PageTab: TabButton {
        required property string symbol
        width: implicitWidth
        leftPadding: 10; rightPadding: 10
        implicitHeight: 38
        icon.source: "qrc:/res/interface/" + symbol + ".svg"
        icon.width: 15; icon.height: 15
        icon.color: checked ? theme.accent : theme.textSecondary
        background: Rectangle {
            color: parent.hovered ? theme.surfaceHover : "transparent"
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 2; color: theme.accent; visible: parent.parent.checked }
        }
    }
    TabBar {
        id: tabs
        objectName: "bookmarkTabs"
        Layout.fillWidth: true
        background: Rectangle { color: "transparent"; Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.borderSubtle } }
        PageTab { text: qsTr("Connection"); symbol: "link-2" }
        PageTab { text: qsTr("Displays"); symbol: "monitor" }
        PageTab { text: qsTr("Video"); symbol: "video" }
        PageTab { text: qsTr("USB devices"); symbol: "usb"; visible: root.showUsb; width: visible ? implicitWidth : 0; enabled: visible }
    }
    Item {
        id: forms
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        implicitHeight: Math.max(connection.implicitHeight, displays.implicitHeight,
                                 video.implicitHeight, root.showUsb ? usb.implicitHeight : 0)
        Form { id: connection; visible: tabs.currentIndex === 0 }
        Form { id: displays; visible: tabs.currentIndex === 1 }
        Form { id: video; visible: tabs.currentIndex === 2 }
        Form { id: usb; visible: tabs.currentIndex === 3 }
    }
}
