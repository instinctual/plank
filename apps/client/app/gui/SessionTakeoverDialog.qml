import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableDialog {
    id: dialog
    property string sessionUser: ""
    property string text: qsTr("Another PLANK client is connected. Taking over disconnects that client and connects you to this workstation.")
    title: qsTr("Take over this session?")
    modal: true
    focus: true
    width: Math.min(450, parent.width - 24)
    closePolicy: Popup.CloseOnEscape
    onOpened: takeOverButton.forceActiveFocus(Qt.TabFocusReason)
    PlankTheme { id: paletteTheme }
    contentItem: PlankFormScroll {
        fieldSpacing: 14
        Label { text: dialog.text; textFormat: Text.PlainText; wrapMode: Text.Wrap; Layout.fillWidth: true }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 38; radius: 6
            color: paletteTheme.accentSoft; border.color: paletteTheme.border
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 12; anchors.rightMargin: 12
                Rectangle { implicitWidth: 7; implicitHeight: 7; radius: 2; color: paletteTheme.accent }
                Label { text: qsTr("In Session"); font.pixelSize: 13; color: paletteTheme.accent }
                Item { Layout.fillWidth: true }
                Label {
                    visible: dialog.sessionUser.length > 0
                    text: dialog.sessionUser; textFormat: Text.PlainText; elide: Text.ElideRight
                    Layout.maximumWidth: dialog.availableWidth * 0.55
                }
            }
        }
    }
    component TakeoverAction: PlankButton {
        id: actionButton
        primary: activeFocus
        Keys.onPressed: event => {
            if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)
                return
            event.accepted = true
            // Holding Return through sign-in must not approve a takeover.
            if (!event.isAutoRepeat)
                actionButton.click()
        }
    }
    footer: PlankDialogActions {
        alignment: Qt.AlignRight
        TakeoverAction {
            id: cancelButton
            text: qsTr("Cancel")
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            KeyNavigation.tab: takeOverButton
            KeyNavigation.backtab: takeOverButton
        }
        TakeoverAction {
            id: takeOverButton
            text: qsTr("Take Over")
            DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            KeyNavigation.tab: cancelButton
            KeyNavigation.backtab: cancelButton
        }
        onAccepted: dialog.accept()
        onRejected: dialog.reject()
    }
}
