import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
    id: control
    PlankTheme { id: theme }
    property string subtitle: ""
    property string workstationName: ""
    property string workstationAddress: ""
    readonly property bool hasWorkstation: !!workstationName || !!workstationAddress
    property url headingIcon
    property bool showCloseButton: false
    property string acceptText: ""

    parent: ApplicationWindow.contentItem
    x: Math.round((parent.width - width) / 2)
    y: Math.round((parent.height - height) / 2)
    padding: 20
    background: Rectangle {
        color: theme.surface
        radius: theme.radiusLarge
        border.color: theme.border
    }
    header: Item {
        visible: control.title.length > 0
        implicitHeight: visible ? heading.implicitHeight + 30 + (control.hasWorkstation ? summary.height + 4 : 0) : 0
        implicitWidth: heading.implicitWidth + 44
        Rectangle {
            id: summary
            visible: control.hasWorkstation
            width: parent.width; height: 62
            color: theme.surfaceRaised; radius: theme.radiusLarge
            Rectangle { anchors.bottom: parent.bottom; height: 1; width: parent.width; color: theme.borderSubtle }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 22; anchors.rightMargin: 22; spacing: 10
                Image { source: summary.visible ? "qrc:/res/interface/monitor.svg" : ""; Layout.preferredWidth: 20; Layout.preferredHeight: 20 }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Label { text: control.workstationName; visible: !!text; Layout.fillWidth: true; textFormat: Text.PlainText; elide: Text.ElideRight; font.weight: Font.DemiBold; font.pixelSize: 14; color: theme.textPrimary }
                    Label { text: control.workstationAddress; visible: !!text; Layout.fillWidth: true; textFormat: Text.PlainText; elide: Text.ElideRight; font.pixelSize: 12; color: theme.textSecondary }
                }
            }
        }
        RowLayout {
            id: heading
            anchors.fill: parent
            anchors.margins: 15
            anchors.topMargin: control.hasWorkstation ? summary.height + 19 : 15
            anchors.leftMargin: 21
            spacing: 11
            Rectangle {
                visible: control.headingIcon.toString() !== ""
                implicitWidth: 38; implicitHeight: 38; radius: 7
                color: theme.accentSoft; border.color: theme.border
                Image { anchors.centerIn: parent; width: 19; height: 19; source: control.headingIcon }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Label {
                    Layout.fillWidth: true
                    text: control.title; textFormat: Text.PlainText; elide: Text.ElideRight
                    font.pixelSize: 22; font.weight: Font.DemiBold; color: theme.textPrimary
                }
                Label {
                    visible: control.subtitle.length > 0
                    Layout.fillWidth: true
                    text: control.subtitle; textFormat: Text.PlainText; elide: Text.ElideRight
                    font.pixelSize: 12; color: theme.textSecondary
                }
            }
            ToolButton {
                visible: control.showCloseButton
                icon.source: "qrc:/qt-session/icons/close.svg"
                icon.width: 16; icon.height: 16
                Accessible.name: qsTr("Close")
                onClicked: control.reject()
            }
        }
    }
    footer: DialogButtonBox {
        visible: count > 0
        alignment: Qt.AlignRight
        padding: 12
        rightPadding: 20
        background: Rectangle {
            color: theme.chrome
            Rectangle { width: parent.width; height: 1; color: theme.borderSubtle }
        }
        delegate: PlankButton {
            primary: DialogButtonBox.buttonRole === DialogButtonBox.AcceptRole ||
                     DialogButtonBox.buttonRole === DialogButtonBox.YesRole
        }
    }
    onAboutToShow: {
        const ok = standardButton(Dialog.Ok)
        if (ok && acceptText) ok.text = acceptText
    }
    onAboutToHide: stackView.forceActiveFocus()
}
