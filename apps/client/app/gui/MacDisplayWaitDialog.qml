import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableDialog {
    modal: true
    focus: true
    width: Math.min(474, parent.width - 24)
    showWorkstationStatus: true
    macHost: true
    topPadding: 32
    bottomPadding: 32
    closePolicy: Popup.CloseOnEscape
    standardButtons: Dialog.Cancel
    PlankTheme { id: theme }
    contentItem: RowLayout {
        spacing: 16
        BusyIndicator { implicitWidth: 26; implicitHeight: 26 }
        Label {
            Layout.fillWidth: true
            text: qsTr("Preparing workstation display…")
            color: theme.textPrimary
            font.pixelSize: 18
            wrapMode: Text.Wrap
        }
    }
}
