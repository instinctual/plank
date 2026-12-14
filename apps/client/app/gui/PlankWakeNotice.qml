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
        color: theme.surfaceRaised
        radius: theme.radiusLarge
        border.color: theme.border
    }
    contentItem: RowLayout {
        spacing: theme.spaceMedium
        BusyIndicator {
            visible: notice.pending
            running: visible
            Layout.preferredWidth: 24
            Layout.preferredHeight: 24
        }
        Image {
            visible: notice.accepted
            source: visible ? "qrc:/res/baseline-check_circle_outline-24px.svg" : ""
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 3
            Label {
                Layout.fillWidth: true
                text: notice.pending ? qsTr("Sending a wake request…") : qsTr("Wake request accepted")
                font.pixelSize: 14
                font.weight: Font.DemiBold
                color: notice.pending ? theme.textPrimary : theme.success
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
                font.pixelSize: 13
                color: theme.textPrimary
            }
        }
        ToolButton {
            objectName: "dismissWake"
            visible: notice.accepted
            Layout.preferredWidth: 32
            Layout.preferredHeight: 32
            padding: 0
            icon.source: "qrc:/res/interface/close.svg"
            icon.width: 16
            icon.height: 16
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
