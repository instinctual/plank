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
    property real unmeasuredDisplayHeight: 0
    readonly property real tallestFormHeight: forms.implicitHeight
    readonly property real tabStripHeight: tabs.implicitHeight + spacing
    spacing: 10
    onShowUsbChanged: if (!showUsb && tabs.currentIndex === 3) tabs.currentIndex = 0
    PlankTheme { id: theme }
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
        implicitHeight: Math.max(connection.implicitHeight, displays.implicitHeight + root.unmeasuredDisplayHeight,
                                 video.implicitHeight, root.showUsb ? usb.implicitHeight : 0)
        PlankFormScroll { id: connection; anchors.fill: parent; visible: tabs.currentIndex === 0 }
        PlankFormScroll { id: displays; anchors.fill: parent; visible: tabs.currentIndex === 1 }
        PlankFormScroll { id: video; anchors.fill: parent; visible: tabs.currentIndex === 2 }
        PlankFormScroll { id: usb; anchors.fill: parent; visible: tabs.currentIndex === 3 }
    }
}
