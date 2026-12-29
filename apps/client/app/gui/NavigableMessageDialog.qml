import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableDialog {
    id: dialog
    property alias text: dialogLabel.text
    property string acceptButtonText
    property string rejectButtonText
    property bool problem: false

    PlankTheme { id: messageTheme }
    width: Math.min(488, parent.width - 32)
    modal: true
    focus: true
    headingRule: false
    headingDot: problem ? messageTheme.danger : "transparent"
    closePolicy: Popup.CloseOnEscape
    onOpened: {
        const acceptButton = standardButton(Dialog.Yes)
        const rejectButton = standardButton(Dialog.No)
        if (acceptButton && acceptButtonText) acceptButton.text = acceptButtonText
        if (rejectButton && rejectButtonText) rejectButton.text = rejectButtonText
        // Qt orders standard buttons by platform. Never choose an action by position.
        const initial = rejectButton || standardButton(Dialog.Ok)
        if (initial) initial.forceActiveFocus(Qt.TabFocusReason)
    }
    contentItem: PlankFormScroll {
        Label {
            id: dialogLabel
            textFormat: Text.PlainText
            color: messageTheme.detail
            font.pixelSize: 17
            lineHeight: 1.26
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }
    footer: PlankDialogActions {
        standardButtons: dialog.standardButtons
        delegate: PlankButton {
            primary: activeFocus || DialogButtonBox.buttonRole === DialogButtonBox.AcceptRole
            implicitWidth: Math.max(116, contentItem.implicitWidth + leftPadding + rightPadding)
            Keys.onReturnPressed: clicked()
            Keys.onEnterPressed: clicked()
            Keys.onRightPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocusReason)
            Keys.onLeftPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.TabFocusReason)
        }
    }
}
