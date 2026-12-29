import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

PlankSizedDialog {
    id: control
    PlankTheme { id: theme }
    property string subtitle: ""
    property alias subtitleLabel: subheading
    property string workstationName: ""
    property string workstationAddress: ""
    readonly property bool hasWorkstation: !!workstationName || !!workstationAddress
    property bool macHost: false
    property bool showWorkstationStatus: false
    property bool workstationChecking: false
    property bool workstationOnline: true
    property bool inSession: false
    property string sessionUser: ""
    property url headingIcon
    property color headingDot: "transparent"
    property bool headingRule: !bookmarkEditor && !hasWorkstation
    property bool showCloseButton: false
    property string acceptText: ""

    padding: bookmarkEditor ? 20 : 24
    topPadding: bookmarkEditor ? 4 : title && !headingRule ? 0 : 20
    bottomPadding: bookmarkEditor ? 10 : 24
    spacing: 0
    Overlay.modal: Rectangle { color: "#a30e1013" }
    background: Rectangle {
        color: theme.canvas
        radius: theme.radiusLarge
        border.color: theme.outline
    }
    header: Item {
        // A child's effective visibility already depends on this header.
        visible: control.hasWorkstation || control.showWorkstationStatus || !!control.title
        implicitHeight: summary.height + (control.title ? heading.implicitHeight +
                            (control.bookmarkEditor ? 22 : control.headingRule ? 36 : 32) : 0)
        implicitWidth: heading.implicitWidth + 2 * control.padding

        Item {
            id: summary
            visible: control.hasWorkstation || control.showWorkstationStatus
            width: parent.width
            height: control.hasWorkstation ? 72 : control.showWorkstationStatus ? 50 : 0
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 22
                anchors.rightMargin: 22
                spacing: 12
                Image {
                    objectName: "workstationPlatform"
                    visible: control.hasWorkstation
                    source: !control.hasWorkstation ? "" : control.macHost ?
                                "qrc:/res/interface/apple.svg" : "qrc:/res/interface/linux.svg"
                    sourceSize: Qt.size(54, 54)
                    Layout.preferredWidth: 27
                    Layout.preferredHeight: 27
                }
                ColumnLayout {
                    visible: control.hasWorkstation
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    spacing: 2
                    Label {
                        text: control.workstationName
                        visible: !!text
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.bold: true
                        font.pixelSize: 18
                        color: theme.textPrimary
                    }
                    Label {
                        text: control.workstationAddress
                        visible: !!text
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: 15
                        color: theme.soft
                    }
                }
                RowLayout {
                    visible: control.showWorkstationStatus
                    Layout.fillWidth: false
                    Layout.maximumWidth: control.hasWorkstation ? summary.width * 0.49 : summary.width - 44
                    spacing: 8
                    PlankStatusDot {
                        hollow: control.workstationChecking || !control.workstationOnline
                        tone: hollow ? theme.soft : control.inSession ? theme.warning : theme.success
                    }
                    Label {
                        objectName: "workstationStatus"
                        text: control.workstationChecking ? qsTr("Checking") :
                              !control.workstationOnline ? qsTr("Offline") :
                              !control.inSession ? qsTr("Online") :
                              control.sessionUser ? qsTr("In Session · %1").arg(control.sessionUser) :
                                                    qsTr("In Session")
                        textFormat: Text.PlainText
                        font.pixelSize: 16
                        color: control.workstationChecking || !control.workstationOnline ? theme.soft : theme.textPrimary
                        elide: Text.ElideRight
                        Layout.minimumWidth: 0
                        Layout.fillWidth: true
                    }
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: theme.outline
            }
        }
        RowLayout {
            id: heading
            visible: !!control.title
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: control.padding
            anchors.rightMargin: control.showCloseButton ? 14 : control.padding
            y: summary.height + (control.bookmarkEditor ? 11 : 18)
            spacing: 10
            Image {
                visible: control.headingIcon.toString() !== ""
                source: control.headingIcon
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
            }
            PlankStatusDot {
                visible: control.headingDot.a > 0
                tone: control.headingDot
            }
            ColumnLayout {
                Layout.fillWidth: !control.bookmarkEditor || !control.subtitle
                Layout.minimumWidth: 0
                spacing: 4
                Label {
                    Layout.fillWidth: true
                    text: control.title
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: 22
                    font.bold: true
                    color: theme.textPrimary
                }
                Label {
                    id: subheading
                    visible: !control.bookmarkEditor && !!control.subtitle
                    Layout.fillWidth: true
                    text: control.subtitle
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: 15
                    color: theme.soft
                }
            }
            Label {
                visible: control.bookmarkEditor && !!control.subtitle
                Layout.fillWidth: true
                text: control.subtitle
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.pixelSize: 16
                color: theme.soft
            }
            ToolButton {
                visible: control.showCloseButton
                icon.source: visible ? "qrc:/res/interface/close.svg" : ""
                icon.width: 22
                icon.height: 22
                icon.color: theme.detail
                implicitWidth: 36
                implicitHeight: 36
                Accessible.name: qsTr("Close")
                onClicked: control.reject()
            }
        }
        Rectangle {
            visible: control.headingRule && !!control.title
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: theme.outline
        }
    }
    footer: PlankDialogActions { visible: count > 0 }
    onAboutToShow: {
        const ok = standardButton(Dialog.Ok)
        if (ok && acceptText) ok.text = acceptText
    }
    onAboutToHide: if (typeof stackView !== "undefined" && stackView) stackView.forceActiveFocus()
}
