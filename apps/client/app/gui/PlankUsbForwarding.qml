import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    id: control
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
    Label {
        text: qsTr("USB forwarding")
        font.bold: true
        Layout.fillWidth: true
    }
    Button {
        id: picker
        objectName: "usbForwardingButton"
        text: selectedCount ? qsTr("%n selected", "", selectedCount) : qsTr("Select devices…")
        Accessible.name: qsTr("Select USB devices to forward")
        onClicked: { control.inventoryRequested(); panel.open() }
    }
    Popup {
        id: panel
        objectName: "usbForwardingPopup"
        parent: Overlay.overlay
        width: Math.min(380, parent ? parent.width - 8 : 380)
        height: Math.min((parent ? parent.height - 8 : 300), Math.min(240, list.contentHeight) + 2 * padding + (control.rows.length ? 0 : emptyLabel.implicitHeight))
        padding: 10
        x: parent ? Math.max(4, Math.min(picker.mapToItem(parent, 0, 0).x + picker.width - width, parent.width - width - 4)) : 0
        y: {
            if (!parent) return 0
            var anchor = picker.mapToItem(parent, 0, 0).y
            return anchor + picker.height + height <= parent.height ? anchor + picker.height : Math.max(4, anchor - height)
        }
        modal: true
        focus: true
        dim: false
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        onClosed: control.detected = ({})
        contentItem: Item {
            Label {
                id: emptyLabel
                anchors.centerIn: parent
                visible: control.rows.length === 0
                text: qsTr("No Tangent Element panels detected")
            }
            ListView {
                id: list
                anchors.fill: parent
                clip: true
                model: control.rows
                ScrollBar.vertical: ScrollBar {}
                delegate: PlankCheckBox {
                    width: list.width
                    text: control.detected[modelData] || qsTr("%1 (disconnected)").arg(control.selected[modelData])
                    objectName: "usbPanelChoice"
                    checked: !!control.selected[modelData]
                    enabled: checked || control.selectedCount < 8
                    onClicked: control.choose(modelData, checked)
                }
            }
        }
        Timer { interval: 2000; repeat: true; running: panel.opened; onTriggered: control.inventoryRequested() }
    }
}
