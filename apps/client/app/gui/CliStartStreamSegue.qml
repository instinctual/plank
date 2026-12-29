import QtQuick 2.0
import QtQuick.Controls 2.2
import QtQuick.Layouts

import ComputerManager 1.0

Item {
    function onSearchingComputer() {
        stageLabel.text = qsTr("Connecting to workstation…")
    }

    function onSearchingApp() {
        stageLabel.text = qsTr("Loading app list…")
    }

    function onAuthenticatingComputer() {
        stageLabel.text = qsTr("Signing in to workstation…")
    }

    function onSessionCreated(appName, session) {
        var component = Qt.createComponent("StreamSegue.qml")
        var segue = component.createObject(stackView, {
            "appName": appName,
            "session": session,
            "quitAfter": true
        })
        stackView.push(segue)
    }

    function onLaunchFailed(message) {
        errorDialog.text = message
        errorDialog.open()
        console.error(message)
    }

    StackView.onActivated: {
        if (!launcher.isExecuted()) {
            toolBar.visible = false

            launcher.searchingComputer.connect(onSearchingComputer)
            launcher.authenticatingComputer.connect(onAuthenticatingComputer)
            launcher.searchingApp.connect(onSearchingApp)
            launcher.sessionCreated.connect(onSessionCreated)
            launcher.failed.connect(onLaunchFailed)
            launcher.execute(ComputerManager)
        }
    }

    PlankTheme { id: theme }
    RowLayout {
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - 48)
        spacing: 16
        visible: !errorDialog.visible
        BusyIndicator {
            implicitWidth: 26
            implicitHeight: 26
            running: visible
        }
        Label {
            id: stageLabel
            Layout.fillWidth: true
            color: theme.textPrimary
            font.pixelSize: 20
            font.bold: true
            wrapMode: Text.Wrap
        }
    }

    ErrorMessageDialog {
        id: errorDialog
        title: qsTr("Unable to start the session")

        onClosed: {
            Qt.quit();
        }
    }

}
