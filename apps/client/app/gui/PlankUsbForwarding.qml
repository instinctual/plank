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
    spacing: 8
    Label { text: qsTr("Tangent Element panels"); font.weight: Font.DemiBold }
    Label {
        text: qsTr("Select the panels to forward to this workstation. Wacom pen input is automatic.")
        Layout.fillWidth: true; wrapMode: Text.Wrap; color: theme.textSecondary
    }
    Label { visible: !control.rows.length; text: qsTr("No Tangent Element panels detected"); color: theme.textSecondary; Layout.topMargin: 12 }
    Repeater {
        id: devices
        objectName: "usbPanelChoices"
        model: control.rows
        delegate: PlankCheckBox {
            required property string modelData
            Layout.fillWidth: true
            text: control.detected[modelData] || qsTr("%1 (disconnected)").arg(control.selected[modelData])
            objectName: "usbPanelChoice"
            checked: !!control.selected[modelData]
            enabled: checked || control.selectedCount < 8
            onClicked: control.choose(modelData, checked)
        }
    }
    Timer { interval: 2000; repeat: true; running: control.inventoryActive; onTriggered: control.inventoryRequested() }
}
