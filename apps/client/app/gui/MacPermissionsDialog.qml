import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableDialog {
    id: dialog
    objectName: "permissionsDialog"
    width: Math.min(652, parent.width - 40)
    title: qsTr("PLANK Client permissions")
    subtitle: qsTr("Review access for Client features on this Mac.")
    modal: true
    focus: true
    topPadding: 0
    closePolicy: Popup.CloseOnEscape

    contentItem: PlankFormScroll {
        MacPermissionsPane { objectName: "permissions"; showHeading: false; Layout.fillWidth: true }
    }
    footer: PlankDialogActions {
        PlankButton {
            objectName: "refreshButton"
            text: qsTr("Refresh")
            flat: true
            DialogButtonBox.buttonRole: DialogButtonBox.ActionRole
            onClicked: macPermissions.refresh()
        }
        PlankButton {
            objectName: "closeButton"
            text: qsTr("Close")
            primary: true
            implicitWidth: Math.max(116, contentItem.implicitWidth + leftPadding + rightPadding)
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
        }
        onRejected: dialog.close()
    }

    onOpened: macPermissions.refresh()
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (dialog.opened && Qt.application.state === Qt.ApplicationActive)
                macPermissions.refresh()
        }
    }
}
