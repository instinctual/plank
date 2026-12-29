import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts

ColumnLayout {
    id: root
    property alias connectionFields: connection.fields
    property alias displayFields: displays.fields
    property alias videoFields: video.fields
    property alias usbFields: usb.fields
    property alias currentPage: tabs.currentIndex
    property bool showUsb: false
    spacing: 15
    onShowUsbChanged: if (!showUsb && tabs.currentIndex === 3) tabs.currentIndex = 0
    PlankTheme { id: theme }
    component PageTab: TabButton {
        id: tab
        required property string symbol
        required property int preferredWidth
        readonly property bool compact: tabs.availableWidth < (root.showUsb ? 600 : 430)
        width: !visible ? 0 : display === AbstractButton.IconOnly
            ? Math.max(0, tabs.availableWidth / (root.showUsb ? 4 : 3) - tabs.spacing)
            : Math.max(compact ? 0 : preferredWidth, implicitContentWidth + 16)
        implicitHeight: 42
        padding: 0
        spacing: 8
        display: tabs.availableWidth < (root.showUsb ? 475 : 345)
            ? AbstractButton.IconOnly : AbstractButton.TextBesideIcon
        font.pixelSize: compact ? 15 : 17
        font.weight: Font.Normal
        font.capitalization: Font.MixedCase
        Material.accent: theme.selectedText
        Material.foreground: theme.detail
        icon.source: "qrc:/res/interface/" + symbol + ".svg"
        icon.width: 20; icon.height: 20
        icon.color: checked ? theme.accent : theme.detail
        ToolTip.text: text
        ToolTip.visible: display === AbstractButton.IconOnly && (hovered || visualFocus)
        background: Rectangle {
            radius: theme.radiusSmall
            color: tab.checked ? theme.selected : tab.hovered ? theme.surfaceHover : "transparent"
            border.width: tab.visualFocus ? 1 : 0
            border.color: theme.focus
            Rectangle {
                visible: tab.checked
                anchors.bottom: parent.bottom
                x: 1; width: parent.width - 2; height: 2
                color: theme.focus
            }
        }
    }
    TabBar {
        id: tabs
        objectName: "bookmarkTabs"
        // The selected tab draws its own underline, including during transitions.
        Material.accent: "transparent"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredHeight: 42
        padding: 0
        spacing: 1
        background: Item {
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.outline }
        }
        PageTab { text: qsTr("Connection"); preferredWidth: 161; symbol: "link-2" }
        PageTab { text: qsTr("Displays"); preferredWidth: 138; symbol: "monitor" }
        PageTab { text: qsTr("Video"); preferredWidth: 116; symbol: "video" }
        PageTab { text: qsTr("USB devices"); preferredWidth: 166; symbol: "usb"; visible: root.showUsb; enabled: visible }
    }
    Item {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        implicitHeight: Math.max(connection.implicitHeight, displays.implicitHeight,
                                 video.implicitHeight, root.showUsb ? usb.implicitHeight : 0)
        PlankFormScroll { id: connection; anchors.fill: parent; visible: tabs.currentIndex === 0; topPadding: 14; fieldSpacing: 9 }
        PlankFormScroll { id: displays; anchors.fill: parent; visible: tabs.currentIndex === 1 }
        PlankFormScroll { id: video; anchors.fill: parent; visible: tabs.currentIndex === 2; topPadding: 14; fieldSpacing: 19 }
        PlankFormScroll { id: usb; anchors.fill: parent; visible: tabs.currentIndex === 3; topPadding: 14 }
    }
}
