import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

NavigableItemDelegate {
    id: entry
    required property var workstation
    required property bool wakeEnabled
    required property bool wakePending
    readonly property bool canWake: wakeEnabled && !workstation.statusUnknown && !workstation.online
    readonly property bool occupied: workstation.online && !workstation.statusUnknown && workstation.inSession
    readonly property string statusText: workstation.statusUnknown ? qsTr("Checking") :
        !workstation.online ? qsTr("Offline") :
        !occupied ? qsTr("Online") :
        workstation.sessionUser ? qsTr("In Session · %1").arg(workstation.sessionUser) : qsTr("In Session")
    readonly property alias actionAnchor: actions
    signal actionsRequested()
    signal wakeRequested()

    PlankTheme { id: theme }
    Accessible.name: workstation.name + ", " + statusText
    hoverEnabled: true
    leftInset: 0
    rightInset: 0
    topInset: 0
    bottomInset: 0
    padding: 0
    leftPadding: 21
    rightPadding: 12
    background: Rectangle {
        color: entry.down ? theme.surfacePressed : entry.highlighted ? theme.selected :
               entry.hovered ? theme.surfaceHover : theme.row
        Rectangle {
            visible: entry.highlighted
            width: 3
            height: parent.height
            color: theme.focus
        }
        Rectangle {
            x: entry.highlighted ? 0 : theme.spaceLarge
            width: parent.width - 2 * x
            anchors.bottom: parent.bottom
            height: 1
            color: entry.highlighted ? theme.selectedRule : theme.hairline
        }
    }

    contentItem: RowLayout {
        spacing: 14
        Image {
            objectName: "bookmarkPlatform"
            Layout.preferredWidth: 27
            Layout.preferredHeight: 27
            source: entry.workstation.macHost ? "qrc:/res/interface/apple.svg" : "qrc:/res/interface/linux.svg"
            sourceSize: Qt.size(54, 54)
            fillMode: Image.PreserveAspectFit
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 4
            Label {
                objectName: "bookmarkName"
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: entry.workstation.name
                color: entry.workstation.online ? theme.textPrimary : theme.detail
                font.pixelSize: 19
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Label {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: entry.workstation.address || qsTr("Address unavailable")
                color: entry.highlighted ? theme.selectedDetail : theme.soft
                font.pixelSize: 15
                elide: Text.ElideRight
            }
        }
        NavigableToolButton {
            objectName: "wakeBookmark"
            visible: entry.canWake
            enabled: visible && !entry.wakePending
            iconSource: "qrc:/res/interface/power.svg"
            icon.color: enabled ? theme.accent : theme.textDisabled
            text: qsTr("Wake PC")
            font.capitalization: Font.MixedCase
            Accessible.name: qsTr("Wake %1").arg(entry.workstation.name)
            onClicked: entry.wakeRequested()
        }
        ColumnLayout {
            Layout.fillWidth: false
            Layout.maximumWidth: entry.occupied ? Math.min(280, entry.width * 0.41) : 134
            Layout.minimumWidth: 90
            spacing: 4
            RowLayout {
                Layout.alignment: Qt.AlignRight
                Layout.fillWidth: false
                spacing: 8
                PlankStatusDot {
                    objectName: "bookmarkStatusDot"
                    hollow: entry.workstation.statusUnknown || !entry.workstation.online
                    tone: hollow ? theme.soft : entry.occupied ? theme.warning : theme.success
                }
                Label {
                    objectName: "bookmarkStatus"
                    Layout.minimumWidth: 0
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: entry.statusText
                    font.pixelSize: 16
                    color: entry.workstation.online && !entry.workstation.statusUnknown ? theme.textPrimary : theme.soft
                    elide: Text.ElideRight
                }
            }
            Label {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                visible: !!entry.workstation.plankHostVersion
                text: qsTr("Host %1").arg(entry.workstation.plankHostVersion || "")
                horizontalAlignment: Text.AlignRight
                color: entry.highlighted ? theme.selectedDetail : theme.soft
                font.pixelSize: 14
                elide: Text.ElideLeft
            }
        }
        NavigableToolButton {
            id: actions
            objectName: "bookmarkActions"
            iconSource: "qrc:/res/interface/ellipsis.svg"
            Accessible.name: qsTr("Actions for %1").arg(entry.workstation.name)
            onClicked: entry.actionsRequested()
        }
    }
}
