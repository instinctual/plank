import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

// A Pane consumes presses that would otherwise activate a bookmark underneath.
Pane {
    id: notice
    required property var feedback
    readonly property bool pending: feedback.pending === true
    readonly property bool accepted: feedback.pending === false
    signal dismissed()

    PlankTheme { id: theme }
    visible: pending || accepted
    padding: theme.spaceMedium
    background: Rectangle {
        color: theme.chrome
        radius: theme.radiusMedium
        border.color: theme.outline
    }
    contentItem: RowLayout {
        spacing: 12
        BusyIndicator {
            visible: notice.pending
            running: visible
            Layout.preferredWidth: 26
            Layout.preferredHeight: 26
        }
        Image {
            visible: notice.accepted
            source: visible ? "qrc:/res/interface/power.svg" : ""
            sourceSize: Qt.size(46, 46)
            Layout.preferredWidth: 23
            Layout.preferredHeight: 23
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            Label {
                Layout.fillWidth: true
                text: notice.pending ? qsTr("Sending a wake request…") : qsTr("Wake request accepted")
                font.pixelSize: 17
                font.bold: true
                color: theme.textPrimary
            }
            Label {
                objectName: "wakeStatus"
                Layout.fillWidth: true
                text: {
                    const name = notice.feedback.name || ""
                    if (!notice.accepted) return name
                    if (!notice.feedback.online) return qsTr("Waiting for %1 to come online.").arg(name)
                    return notice.feedback.inSession ? qsTr("%1 is online and in a session.").arg(name)
                                                     : qsTr("%1 is online.").arg(name)
                }
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                font.pixelSize: 15
                color: theme.detail
            }
        }
        ToolButton {
            objectName: "dismissWake"
            visible: notice.accepted
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            padding: 0
            icon.source: "qrc:/res/interface/close.svg"
            icon.width: 20
            icon.height: 20
            icon.color: theme.detail
            Accessible.name: qsTr("Dismiss wake notification")
            onClicked: notice.dismissed()
        }
    }

    // Only a new acknowledgement starts the clock. Polls can update the
    // status during those five seconds without extending the notification.
    onAcceptedChanged: {
        expiration.stop()
        opacity = 1
        if (accepted) expiration.start()
    }
    SequentialAnimation {
        id: expiration
        PauseAnimation { objectName: "wakeHold"; duration: 5000 }
        NumberAnimation { target: notice; property: "opacity"; to: 0; duration: 250; easing.type: Easing.OutQuad }
        onFinished: notice.dismissed()
    }
}
