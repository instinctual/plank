import QtQuick 2.0
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.2

NavigableDialog {
    id: dialog

    PlankTheme {
        id: messageTheme
    }

    property alias text: dialogLabel.dialogText
    property alias showSpinner: dialogSpinner.visible
    property alias imageSrc: dialogImage.source
    property string acceptButtonText
    property string rejectButtonText

    onOpened: {
        if (acceptText && standardButton(Dialog.Ok)) standardButton(Dialog.Ok).text = acceptText
        var acceptButton = standardButton(Dialog.Yes)
        var rejectButton = standardButton(Dialog.No)
        if (acceptButton && acceptButtonText !== "") {
            acceptButton.text = acceptButtonText
        }
        if (rejectButton && rejectButtonText !== "") {
            rejectButton.text = rejectButtonText
        }
        // Force keyboard focus on the label so keyboard navigation works
        if (dialogButtonBox.count > 0) {
            dialogButtonBox.itemAt(dialogButtonBox.count - 1).forceActiveFocus(Qt.TabFocus)
        }
    }

    contentItem: PlankFormScroll {
        RowLayout {
            Layout.fillWidth: true
            spacing: 16

            BusyIndicator {
                id: dialogSpinner
                visible: false
                running: visible
            }

            Image {
                id: dialogImage
                source: (standardButtons & Dialog.Yes) ?
                            "qrc:/res/baseline-help_outline-24px.svg" :
                            "qrc:/res/baseline-error_outline-24px.svg"
                sourceSize {
                    // The icon should be square so use the height as the width too
                    width: 36
                    height: 36
                }
                visible: !showSpinner && source.toString() !== ""
            }

            Label {
                property string dialogText

                id: dialogLabel
                textFormat: Text.PlainText
                text: dialogText
                color: messageTheme.textPrimary
                font.pointSize: 11
                wrapMode: Text.Wrap

                // Cap the width so the dialog doesn't grow horizontally forever. This
                // will cause word wrap to kick in.
                Layout.maximumWidth: 400
                Layout.fillWidth: true
            }
        }
    }

    footer: PlankDialogActions {
        id: dialogButtonBox
        standardButtons: dialog.standardButtons

        delegate: PlankButton {
            primary: DialogButtonBox.buttonRole === DialogButtonBox.AcceptRole

            Keys.onReturnPressed: clicked()
            Keys.onEnterPressed: clicked()
            Keys.onRightPressed: nextItemInFocusChain(true).forceActiveFocus(Qt.TabFocus)
            Keys.onLeftPressed: nextItemInFocusChain(false).forceActiveFocus(Qt.TabFocus)
        }
    }
}
