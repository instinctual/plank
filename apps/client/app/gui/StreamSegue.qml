import QtQuick 2.0
import QtQuick.Controls 2.2
import QtQuick.Window 2.2
import QtQuick.Layouts

import Session 1.0

Item {
    id: progress
    PlankTheme { id: theme }
    property bool macHost: false
    property Session session
    property string bookmarkName
    property string bookmarkAddress
    property string publishedSessionUser
    property string appName
    property string stageText : isResume ? qsTr("Resuming %1…").arg(appName) :
                                           qsTr("Starting %1…").arg(appName)
    property bool isResume : false
    property bool quitAfter : false

    function stageStarting(stage)
    {
        // Update the spinner text
        stageText = qsTr("Starting %1…").arg(stage)
    }

    function stageFailed(stage, errorCode, failingPorts)
    {
        // Display the error dialog after Session::exec() returns
        streamSegueErrorDialog.text = qsTr("Starting %1 failed: Error %2").arg(stage).arg(errorCode)

        if (failingPorts) {
            streamSegueErrorDialog.text += "\n\n" + qsTr("Check your firewall and port forwarding rules for port(s): %1").arg(failingPorts)
        }
    }

    function connectionStarted()
    {
        // Hide the UI contents so the user doesn't
        // see them briefly when we pop off the StackView
        stageSpinner.visible = false
        stageLabel.visible = false
        hintText.visible = false

        // Hide the window now that streaming has begun
        window.visible = false
    }

    function sessionCleanupWaitChanged(waiting, text)
    {
        if (waiting) {
            stageText = text
        }
        cancelWaitButton.visible = waiting
    }

    function activeSessionTakeoverRequested(text)
    {
        activeSessionTakeoverDialog.text = text
        activeSessionTakeoverDialog.open()
    }

    function displayLaunchError(text, transferred)
    {
        // Display the error dialog after Session::exec() returns
        streamSegueErrorDialog.transferred = !!transferred
        streamSegueErrorDialog.workstationName = bookmarkName
        streamSegueErrorDialog.workstationAddress = bookmarkAddress
        streamSegueErrorDialog.macHost = macHost
        streamSegueErrorDialog.text = text
        console.error(text)
    }

    function displayLaunchWarning(text)
    {
        // This toast appears for 3 seconds, just shorter than how long
        // Session will wait for it to be displayed. This gives it time
        // to transition to invisible before continuing.
        launchWarning.text = text
        warningTimer.restart()
        console.warn(text)
    }

    function sessionFinished()
    {
        activeSessionTakeoverDialog.close()
        if (quitAfter) {
            if (streamSegueErrorDialog.text) {
                // Quit when the error dialog is acknowledged
                streamSegueErrorDialog.quitAfter = quitAfter
                streamSegueErrorDialog.open()
            }
            else {
                // Quit immediately
                Qt.quit()
            }
        } else {
            // Exit this view
            stackView.pop()

            // Show the Qt window again after streaming
            window.visible = true

            // Display any launch errors. We do this after
            // the Qt UI is visible again to prevent losing
            // focus on the dialog.
            if (streamSegueErrorDialog.text) {
                streamSegueErrorDialog.quitAfter = quitAfter
                streamSegueErrorDialog.open()
            }
        }
    }

    function sessionReadyForDeletion()
    {
        // Garbage collect the Session object since it's pretty heavyweight
        // and keeps session-owned resources alive until it is deleted.
        session = null
        gc()
    }

    StackView.onDeactivating: {
        // Show the toolbar again when popped off the stack
        toolBar.visible = true
    }

    StackView.onActivated: {
        // Hide the toolbar before we start loading
        toolBar.visible = false

        // Hook up our signals
        session.stageStarting.connect(stageStarting)
        session.stageFailed.connect(stageFailed)
        session.connectionStarted.connect(connectionStarted)
        session.sessionCleanupWaitChanged.connect(sessionCleanupWaitChanged)
        session.activeSessionTakeoverRequested.connect(activeSessionTakeoverRequested)
        session.displayLaunchError.connect(displayLaunchError)
        session.displayLaunchWarning.connect(displayLaunchWarning)
        session.sessionFinished.connect(sessionFinished)
        session.readyForDeletion.connect(sessionReadyForDeletion)

        // Kick off the stream
        spinnerTimer.start()
        streamLoader.active = true
    }

    SessionTakeoverDialog {
        id: activeSessionTakeoverDialog
        macHost: progress.macHost
        workstationName: bookmarkName
        workstationAddress: bookmarkAddress
        sessionUser: publishedSessionUser

        onAccepted: session.respondToActiveSessionTakeover(true)
        onRejected: session.respondToActiveSessionTakeover(false)
    }

    Timer {
        id: spinnerTimer

        // Display the spinner appearance a bit to allow us to reach
        // the code in Session.exec() that pumps the event loop.
        // If we display it immediately, it will briefly hang in the
        // middle of the animation on Windows, which looks very
        // obviously broken.
        interval: 100
        onTriggered: stageSpinner.running = true
    }

    Loader {
        id: streamLoader
        active: false
        asynchronous: true

        onLoaded: {
            hintText.text = qsTr("Tip:") + " " + qsTr("Press %1 to disconnect your session").arg(qsTr("Ctrl+Alt+Shift+Q"))

            // Garbage collect QML stuff before we start streaming,
            // since we'll probably be streaming for a while and we
            // won't be able to GC during the stream.
            gc()

            // Run the streaming session to completion
            session.exec(Window.window)
        }

        sourceComponent: Item {}
    }

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - 48)
        spacing: 24
        RowLayout {
            Layout.fillWidth: true
            spacing: 16
            BusyIndicator {
                id: stageSpinner
                running: false
                implicitWidth: 26
                implicitHeight: 26
            }
            Label {
                id: stageLabel
                Layout.fillWidth: true
                text: progress.stageText
                textFormat: Text.PlainText
                color: theme.textPrimary
                font.pixelSize: 20
                font.bold: true
                wrapMode: Text.Wrap
            }
        }
        PlankButton {
            id: cancelWaitButton
            Layout.alignment: Qt.AlignHCenter
            Layout.minimumWidth: 110
            visible: false
            text: qsTr("Cancel")
            onClicked: session.cancelConnectionStart()
        }
    }

    Label {
        id: hintText
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 50
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 48
        opacity: warningTimer.running ? 0 : 1
        color: theme.soft
        font.pixelSize: 16
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
    }

    Timer { id: warningTimer; interval: 3000 }
    Pane {
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 36
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(508, parent.width - 48)
        visible: warningTimer.running
        padding: 16
        background: Rectangle {
            color: theme.surfaceRaised
            border.color: theme.outline
            radius: theme.radiusMedium
        }
        contentItem: RowLayout {
            spacing: 12
            PlankStatusDot {
                tone: theme.warning
                Layout.alignment: Qt.AlignTop
                Layout.topMargin: 6
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4
                Label {
                    text: qsTr("Audio warning")
                    color: theme.textPrimary
                    font.pixelSize: 17
                    font.bold: true
                }
                Label {
                    id: launchWarning
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: theme.detail
                    font.pixelSize: 16
                }
            }
        }
    }
}
