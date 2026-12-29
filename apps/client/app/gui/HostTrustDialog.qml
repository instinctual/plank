import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableDialog {
    id: dialog
    property string endpoint
    property string previousKey
    property string replacementKey
    title: qsTr("Host identity changed")
    headingDot: theme.warning
    headingRule: false
    modal: true
    focus: true
    width: Math.min(570, parent.width - 40)
    closePolicy: Popup.CloseOnEscape
    onOpened: {
        details.checked = false
        body.contentItem.contentY = 0
        cancelButton.forceActiveFocus(Qt.TabFocusReason)
    }

    PlankTheme { id: theme }
    component Explanation: Label {
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        Layout.fillWidth: true
        color: theme.detail
        font.pixelSize: 17
        lineHeight: 1.26
    }
    contentItem: PlankFormScroll {
        id: body
        fieldSpacing: 14
        Explanation {
            visible: !!dialog.endpoint && dialog.endpoint !== dialog.workstationAddress
            text: dialog.endpoint
            wrapMode: Text.WrapAnywhere
            font.bold: true
        }
        Explanation {
            text: qsTr("This workstation is using a different public key. The Host may have been reinstalled or replaced, or someone may be intercepting your connection.")
        }
        Explanation {
            text: qsTr("No credentials have been sent. Verify the new key with your administrator before continuing.")
        }
        Button {
            id: details
            text: checked ? qsTr("Hide details") : qsTr("Show details")
            checkable: true
            flat: true
            display: AbstractButton.TextBesideIcon
            LayoutMirroring.enabled: true
            icon.source: checked ? "qrc:/res/interface/chevron-up.svg" : "qrc:/res/interface/chevron-down.svg"
            icon.width: 16
            icon.height: 16
            icon.color: theme.accent
            leftPadding: 0
            rightPadding: 0
            font.pixelSize: 16
            palette.buttonText: theme.accent
        }
        Repeater {
            model: details.checked ? [qsTr("Previous public key"), qsTr("Replacement public key")] : []
            ColumnLayout {
                required property string modelData
                required property int index
                Layout.fillWidth: true
                spacing: 6
                Label { text: parent.modelData; color: theme.soft; font.pixelSize: 15 }
                Label {
                    text: parent.index === 0 ? dialog.previousKey : dialog.replacementKey
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAnywhere
                    color: theme.textPrimary
                    font.family: "monospace"
                    font.pixelSize: 16
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                }
            }
        }
    }
    footer: PlankDialogActions {
        PlankButton {
            id: cancelButton
            text: qsTr("Cancel")
            primary: activeFocus
            implicitWidth: Math.max(100, contentItem.implicitWidth + leftPadding + rightPadding)
            DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
            Keys.onReturnPressed: dialog.reject()
            Keys.onEnterPressed: dialog.reject()
        }
        PlankButton {
            text: qsTr("Trust Replacement Host")
            primary: activeFocus
            DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
        }
        onAccepted: dialog.accept()
        onRejected: dialog.reject()
    }
}
