import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// The installer and the in-app review share the same permission state.
// The installer keeps native controls and follows the system appearance.
ColumnLayout {
    id: pane
    spacing: 0
    property bool showHeading: true
    readonly property color titleColor: showHeading ? nativePalette.windowText : theme.textPrimary
    readonly property color detailColor: showHeading ? nativePalette.text : theme.detail
    readonly property color separator: showHeading ? nativePalette.mid : theme.outline
    SystemPalette { id: nativePalette }
    PlankTheme { id: theme }

    Label {
        visible: pane.showHeading
        text: qsTr("PLANK Client setup")
        color: pane.titleColor
        font.pixelSize: 22
        font.bold: true
    }
    Label {
        visible: pane.showHeading
        text: qsTr("Version %1").arg(Qt.application.version)
        color: pane.detailColor
        font.pixelSize: 15
        Layout.topMargin: 4
        Layout.bottomMargin: 18
    }
    Rectangle { visible: pane.showHeading; Layout.fillWidth: true; height: 1; color: pane.separator }
    Repeater {
        model: macPermissions.rows
        delegate: ColumnLayout {
            id: row
            required property var modelData
            required property int index
            Layout.fillWidth: true
            spacing: 0
            RowLayout {
                Layout.fillWidth: true
                Layout.minimumHeight: 90
                spacing: 16
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 268
                    Layout.minimumWidth: 0
                    Layout.topMargin: 10
                    Layout.bottomMargin: 10
                    spacing: 4
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.name
                        color: pane.titleColor
                        wrapMode: Text.Wrap
                        font.pixelSize: 17
                        font.bold: true
                    }
                    Label {
                        Layout.fillWidth: true
                        text: row.modelData.detail
                        color: pane.detailColor
                        wrapMode: Text.Wrap
                        font.pixelSize: 15
                    }
                }
                RowLayout {
                    Layout.preferredWidth: 156
                    Layout.minimumWidth: 0
                    Layout.fillWidth: true
                    spacing: 8
                    PlankStatusDot {
                        hollow: row.modelData.unrequested === true || !row.modelData.actionable
                        tone: hollow ? theme.soft : row.modelData.verified ? theme.success : theme.warning
                    }
                    Label {
                        objectName: "permissionStatus" + row.index
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: row.modelData.status
                        color: pane.titleColor
                        wrapMode: Text.Wrap
                        font.pixelSize: 16
                    }
                }
                Loader {
                    Layout.minimumWidth: implicitWidth
                    sourceComponent: pane.showHeading ? nativeButton : reviewButton
                    enabled: row.modelData.actionable
                    Component {
                        id: nativeButton
                        Button {
                            text: qsTr("Open Settings")
                            Accessible.name: row.modelData.name + ": " + text
                            onClicked: macPermissions.request(row.index)
                        }
                    }
                    Component {
                        id: reviewButton
                        PlankButton {
                            text: qsTr("Open Settings")
                            Accessible.name: row.modelData.name + ": " + text
                            onClicked: macPermissions.request(row.index)
                        }
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; height: 1; color: pane.separator }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 12
        visible: !!macPermissions.error
        spacing: 8
        PlankStatusDot { tone: theme.danger }
        Label {
            Layout.fillWidth: true
            text: macPermissions.error
            textFormat: Text.PlainText
            color: pane.titleColor
            wrapMode: Text.Wrap
            font.pixelSize: 15
        }
    }
    Label {
        Layout.fillWidth: true
        Layout.topMargin: 12
        wrapMode: Text.Wrap
        color: pane.detailColor
        font.pixelSize: 15
        text: qsTr("Desktop video works without these permissions. Allowing access does not turn on forwarding.")
    }
}
