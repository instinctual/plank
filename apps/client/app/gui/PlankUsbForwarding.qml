import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: control
    property bool inventoryActive: false
    onInventoryActiveChanged: if (inventoryActive) inventoryRequested()
    property var selected: ({})
    property var detected: ({})
    readonly property int selectedCount: Object.keys(selected).length
    readonly property var rows: {
        var keys = Object.keys(detected)
        Object.keys(selected).forEach(function(key) {
            if (!detected[key]) keys.push(key)
        })
        return keys.sort(function(a, b) {
            return (detected[a] || selected[a]).localeCompare(detected[b] || selected[b])
        })
    }
    signal inventoryRequested()
    function updateInventory(devices) {
        if (JSON.stringify(devices) !== JSON.stringify(detected)) detected = devices
    }
    function choose(key, enabled) {
        var next = Object.assign({}, selected)
        if (enabled) {
            if (!detected[key] || selectedCount >= 8) return
            next[key] = detected[key]
        } else {
            delete next[key]
        }
        selected = next
    }
    PlankTheme { id: theme }
    spacing: 0
    PlankSection {
        Layout.fillWidth: true
        title: qsTr("Tangent Element panels")
        symbol: "usb"
    }
    Label {
        text: qsTr("Select the panels to forward to this workstation. Wacom pen input is automatic.")
        Layout.fillWidth: true
        Layout.topMargin: 12
        Layout.bottomMargin: 14
        wrapMode: Text.Wrap
        color: theme.detail
        font.pixelSize: 16
    }
    Label {
        visible: !control.rows.length
        text: qsTr("No Tangent Element panels detected")
        color: theme.soft
        font.pixelSize: 16
        Layout.fillWidth: true
        Layout.topMargin: 12
        wrapMode: Text.Wrap
    }
    Repeater {
        id: devices
        objectName: "usbPanelChoices"
        model: control.rows
        delegate: PlankCheckBox {
            id: panel
            required property int index
            required property string modelData
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            implicitHeight: Math.max(59, implicitContentHeight + 20)
            leftPadding: 15
            rightPadding: 15
            spacing: 13
            font.pixelSize: 17
            text: control.detected[modelData] || qsTr("%1 (disconnected)").arg(control.selected[modelData])
            objectName: "usbPanelChoice"
            checked: !!control.selected[modelData]
            enabled: checked || control.selectedCount < 8
            onClicked: control.choose(modelData, checked)
            background: Rectangle {
                color: panel.hovered ? theme.surfaceHover : panel.index % 2 ? theme.rowAlt : theme.row
                Rectangle { anchors.bottom: parent.bottom; height: 1; width: parent.width; color: theme.hairline }
            }
        }
    }
    Timer { interval: 2000; repeat: true; running: control.inventoryActive; onTriggered: control.inventoryRequested() }
}
