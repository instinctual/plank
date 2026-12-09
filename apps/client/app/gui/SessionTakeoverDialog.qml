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
    onOpened: cancelButton.forceActiveFocus(Qt.TabFocus)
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
    footer: PlankDialogActions {
        alignment: Qt.AlignRight
        PlankButton {
            id: cancelButton
            text: qsTr("Cancel")
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            Keys.onReturnPressed: dialog.reject()
            Keys.onEnterPressed: dialog.reject()
        }
        PlankButton {
            primary: true; text: qsTr("Take Over")
            DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
        }
        onAccepted: dialog.accept()
        onRejected: dialog.reject()
    }
}
