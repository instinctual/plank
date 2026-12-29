import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableDialog {
    id: dialog
    property string text: qsTr("Taking over will disconnect the other PLANK client and open the existing session here.")
    title: qsTr("Take over this session?")
    inSession: true
    showWorkstationStatus: true
    headingRule: false
    modal: true
    focus: true
    width: Math.min(474, parent.width - 24)
    closePolicy: Popup.CloseOnEscape
    onOpened: takeOverButton.forceActiveFocus(Qt.TabFocusReason)

    PlankTheme { id: theme }
    contentItem: PlankFormScroll {
        Label {
            text: dialog.text
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            Layout.fillWidth: true
            color: theme.detail
            font.pixelSize: 17
            lineHeight: 1.3
        }
    }
    component TakeoverAction: PlankButton {
        id: actionButton
        primary: activeFocus
        flat: DialogButtonBox.buttonRole === DialogButtonBox.RejectRole && !primary
        implicitWidth: Math.max(DialogButtonBox.buttonRole === DialogButtonBox.RejectRole ? 100 : 124,
                                contentItem.implicitWidth + leftPadding + rightPadding)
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
