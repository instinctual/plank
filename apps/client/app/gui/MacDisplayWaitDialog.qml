import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableDialog {
    modal: true
    focus: true
    width: Math.min(420, parent.width - 24)
    closePolicy: Popup.CloseOnEscape
    standardButtons: Dialog.Cancel
    contentItem: RowLayout {
        spacing: 14
        BusyIndicator { implicitWidth: 32; implicitHeight: 32 }
        Label {
            Layout.fillWidth: true
            text: qsTr("Preparing workstation display…")
            wrapMode: Text.Wrap
        }
    }
}
