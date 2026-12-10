import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

import ComputerModel 1.0

import ComputerManager 1.0
import StreamingPreferences 1.0
import SystemProperties 1.0

GridView {
    property ComputerModel computerModel : createModel()

    id: pcGrid

    PlankTheme {
        id: theme
    }

    focus: true
    activeFocusOnTab: true
    Accessible.name: qsTr("Workstations")
    topMargin: 16
    bottomMargin: 24
    readonly property int sideMargin: 24
    cellWidth: width
    cellHeight: 73
    flickableDirection: Flickable.VerticalFlick
    boundsBehavior: Flickable.OvershootBounds
    clip: true
    readonly property real editorHeaderHeight: editBookmarkDialog.header.implicitHeight
    readonly property int bookmarkListHeight: Math.ceil(topMargin + count * cellHeight + bottomMargin)
    Component.onCompleted: {
        // Don't show any highlighted item until interacting with them.
        // We do this here instead of onActivated to avoid losing the user's
        // selection when backing out of a different page of the app.
        currentIndex = -1
        console.info("PLANK bookmark page ready")
    }

    // Note: Any initialization done here that is critical for streaming must
    // also be done in CliStartStreamSegue.qml, since this code does not run
    // for command-line initiated streams.
    StackView.onActivated: {
        // Setup signals on CM
        ComputerManager.computerAddCompleted.connect(addComplete)

    }

    StackView.onDeactivating: {
        ComputerManager.computerAddCompleted.disconnect(addComplete)
    }

    function authenticationComplete(error, pcIndex, signInDenied)
    {
        authenticationTakeoverDialog.close()
        hostTrustDialog.close()
        loginDialog.pending = false
        if (signInDenied && pcIndex >= 0) {
            loginDialog.pcIndex = pcIndex
            loginDialog.signInError = qsTr("Sign-in failed. Check your username and password, then try again.")
            loginDialog.open()
            return
        }
        loginDialog.close()
        loginDialog.retryUsername = ""
        if (error !== undefined) {
            errorDialog.text = error
            errorDialog.open()
        } else {
            launchPlankDesktop(pcIndex)
        }
    }

    function launchPlankDesktop(pcIndex)
    {
        var session = computerModel.createSessionForPlankDesktop(pcIndex)
        if (session === null) {
            errorDialog.text = qsTr("The workstation did not provide its Desktop session.")
            errorDialog.open()
            return
        }

        var component = Qt.createComponent("StreamSegue.qml")
        var segue = component.createObject(stackView, {
                                               "appName": qsTr("Desktop"),
                                               "session": session,
                                               "isResume": false,
                                               "bookmarkName": loginDialog.workstationName,
                                               "bookmarkAddress": loginDialog.workstationAddress,
                                               "publishedSessionUser": loginDialog.publishedSessionUser
                                           })
        stackView.push(segue)
    }

    function addComplete(success)
    {
        if (!success) {
            errorDialog.text = qsTr("Unable to connect to the specified PC.")

            errorDialog.open()
        }
    }

    function createModel()
    {
        var model = Qt.createQmlObject('import ComputerModel 1.0; ComputerModel {}', parent, '')
        model.initialize(ComputerManager)
        model.authenticationCompleted.connect(authenticationComplete)
        model.authenticationTakeoverRequested.connect(function(user) {
            authenticationTakeoverDialog.sessionUser = user
            authenticationTakeoverDialog.open()
        })
        model.authenticationTrustRequested.connect(function(endpoint, previousKey, replacementKey) {
            hostTrustDialog.endpoint = endpoint
            hostTrustDialog.previousKey = previousKey
            hostTrustDialog.replacementKey = replacementKey
            hostTrustDialog.open()
        })
        model.authenticationCancelled.connect(function() {
            loginDialog.pending = false
            loginDialog.retryUsername = ""
            authenticationTakeoverDialog.close()
            hostTrustDialog.close()
            loginDialog.close()
        })
        model.relayWakeCompleted.connect(function(error) {
            if (error !== undefined) {
                errorDialog.text = error
                errorDialog.open()
            }
        })
        return model
    }

    Row {
        anchors.centerIn: parent
        spacing: theme.spaceMedium
        visible: pcGrid.count === 0

        BusyIndicator {
            id: searchSpinner
            visible: StreamingPreferences.enableMdns
        }

        Label {
            height: searchSpinner.height
            elide: Label.ElideRight
            text: StreamingPreferences.enableMdns ? qsTr("Searching for compatible hosts on your local network...")
                                                  : qsTr("Automatic PC discovery is disabled. Add your PC manually.")
            color: theme.textSecondary
            font.pointSize: 15
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.Wrap
        }
    }

    model: computerModel

    delegate: NavigableItemDelegate {
        id: pcEntry
        width: pcGrid.cellWidth
        height: pcGrid.cellHeight
        leftInset: pcGrid.sideMargin / 2
        rightInset: leftInset
        grid: pcGrid
        function sessionStatusText() {
            if (model.statusUnknown)
                return qsTr("Checking")
            if (!model.online)
                return qsTr("Offline")
            if (!model.inSession)
                return qsTr("Online")
            if (model.sessionUser)
                return qsTr("In Session - %1").arg(model.sessionUser)
            return qsTr("In Session")
        }

        Accessible.name: model.inSession ?
                          (model.sessionUser ? qsTr("%1, in session - %2").arg(model.name).arg(model.sessionUser)
                                             : qsTr("%1, in session").arg(model.name))
                          : model.name
        enabled: !loginDialog.pending
        hoverEnabled: true

        background: Rectangle {
            radius: 3
            color: pcEntry.down ? theme.surfacePressed :
                   (pcEntry.hovered || pcEntry.highlighted ? theme.surfaceHover : "transparent")
            border.width: pcEntry.highlighted ? 1 : 0
            border.color: theme.accent
            Rectangle {
                x: pcGrid.sideMargin - pcEntry.leftInset; width: parent.width - 2 * x; anchors.bottom: parent.bottom
                height: 1; color: theme.borderSubtle
            }
        }

        property alias pcContextMenu : pcContextMenuLoader.item
        function openActions() {
            pcContextMenu.popup(moreButton, moreButton.width - pcContextMenu.width, moreButton.height)
        }

        Column {
            id: workstationIdentity
            anchors.left: parent.left
            anchors.leftMargin: pcGrid.sideMargin
            anchors.right: workstationStatus.left
            anchors.rightMargin: 24
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            Label {
                objectName: "bookmarkName"
                width: parent.width
                textFormat: Text.PlainText
                text: model.name
                color: theme.textPrimary
                font.pixelSize: 16
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }

            Label {
                width: parent.width
                textFormat: Text.PlainText
                font.family: "monospace"
                text: model.address ? model.address : qsTr("Address unavailable")
                color: theme.textSecondary
                font.pointSize: 10
                elide: Text.ElideRight
            }
        }

        Column {
            id: workstationStatus
            width: Math.min(pcEntry.width * 0.41, model.inSession && model.sessionUser ? 280 : 140)
            anchors.right: moreButton.left
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3

            RowLayout {
                width: parent.width
                spacing: 0
                Item { Layout.fillWidth: true }
                Rectangle {
                    width: 7; height: 7
                    Layout.rightMargin: 6
                    radius: model.inSession && model.online ? 2 : 4
                    color: model.online && !model.statusUnknown ? occupancyLabel.color : "transparent"
                    border.color: occupancyLabel.color
                }
                Label {
                    id: occupancyLabel
                    text: model.statusUnknown ? qsTr("Checking") :
                          !model.online ? qsTr("Offline") :
                          model.inSession ? qsTr("In Session") : qsTr("Online")
                    color: model.statusUnknown ? theme.textSecondary :
                           !model.online ? theme.textDisabled :
                           model.inSession ? theme.warning : theme.success
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    Layout.minimumWidth: implicitWidth
                }
                Label {
                    visible: model.online && !model.statusUnknown && model.inSession && !!model.sessionUser
                    textFormat: Text.PlainText
                    text: " - " + (model.sessionUser || "")
                    elide: Text.ElideRight
                    color: occupancyLabel.color
                    font: occupancyLabel.font
                    Layout.minimumWidth: 0
                    Layout.maximumWidth: Math.max(0, workstationStatus.width - occupancyLabel.implicitWidth)
                }
            }

            Label {
                width: parent.width
                textFormat: Text.PlainText
                text: model.plankHostVersion ?
                          qsTr("Host %1").arg(model.plankHostVersion) : " "
                color: theme.textSecondary
                font.pointSize: 9
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
            }
        }

        Loader {
            id: pcContextMenuLoader
            active: true
            sourceComponent: NavigableMenu {
                id: pcContextMenu
                MenuItem {
                    enabled: false
                    implicitHeight: 29
                    contentItem: RowLayout {
                        Label { text: qsTr("PC status"); color: theme.textSecondary; font.pixelSize: 11; Layout.fillWidth: true }
                        Label { text: pcEntry.sessionStatusText(); textFormat: Text.PlainText; color: theme.textPrimary; elide: Text.ElideRight; font.pixelSize: 12; Layout.maximumWidth: 150 }
                    }
                }
                NavigableMenuItem {
                    parentMenu: pcContextMenu
                    text: qsTr("Wake PC")
                    icon.source: "qrc:/res/interface/activity.svg"
                    visible: computerModel.relayWakeEnabled && model.manualBookmark &&
                             !model.statusUnknown && !model.online
                    onTriggered: computerModel.requestRelayWake(index)
                }
                NavigableMenuItem {
                    parentMenu: pcContextMenu
                    objectName: "editBookmarkAction"
                    text: qsTr("Edit bookmark…")
                    icon.source: "qrc:/res/interface/pencil.svg"
                    visible: model.manualBookmark
                    onTriggered: {
                        editBookmarkDialog.pcIndex = index
                        editBookmarkDialog.originalAddress = model.address
                        editBookmarkDialog.originalNickname = model.name
                        editBookmarkDialog.scalingIndex =
                                computerModel.plankScalingChoice(index)
                        editBookmarkDialog.hostLayoutIndex =
                                computerModel.plankHostLayoutChoice(index)
                        editBookmarkDialog.virtualMode1Index =
                                computerModel.plankVirtualMode1Choice(index)
                        editBookmarkDialog.virtualMode2Index =
                                computerModel.plankVirtualMode2Choice(index)
                        editBookmarkDialog.originalProfile = computerModel.plankVideoProfile(index)
                        editBookmarkDialog.originalCaptureSource =
                                computerModel.plankCaptureSource(index)
                        editBookmarkDialog.originalProfileBitratesKbps =
                                computerModel.plankProfileBitratesKbps(index)
                        editBookmarkDialog.open()
                    }
                }
                NavigableMenuItem {
                    parentMenu: pcContextMenu
                    text: qsTr("Rename PC")
                    onTriggered: {
                        renamePcDialog.pcIndex = index
                        renamePcDialog.originalName = model.name
                        renamePcDialog.open()
                    }
                    visible: !model.manualBookmark
                }
                NavigableMenuItem {
                    parentMenu: pcContextMenu
                    text: qsTr("Delete…")
                    icon.source: "qrc:/res/interface/trash-2.svg"
                    onTriggered: {
                        deletePcDialog.pcIndex = index
                        deletePcDialog.pcName = model.name
                        deletePcDialog.open()
                    }
                }
            }
        }

        onClicked: {
            if (model.online) {
                loginDialog.workstationName = model.name
                loginDialog.workstationAddress = model.address || ""
                loginDialog.publishedSessionUser = model.inSession ? (model.sessionUser || "") : ""
                loginDialog.signInError = ""
                loginDialog.retryUsername = ""
                if (model.authorized) {
                    launchPlankDesktop(index)
                }
                else {
                    loginDialog.pcIndex = index
                    loginDialog.open()
                }
            } else if (!model.online) {
                // Using open() here because it may be activated by keyboard
                openActions()
            }
        }

        onPressAndHold: {
            // popup() ensures the menu appears under the mouse cursor
            if (pcContextMenu.popup) {
                pcContextMenu.popup()
            }
            else {
                // Qt 5.9 doesn't have popup()
                openActions()
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton;
            onClicked: {
                parent.pressAndHold()
            }
        }

        NavigableToolButton {
            id: moreButton
            objectName: "bookmarkActions"
            anchors.right: parent.right
            anchors.rightMargin: pcGrid.sideMargin
            anchors.verticalCenter: parent.verticalCenter
            width: 36; height: 36
            iconSource: "qrc:/res/interface/ellipsis.svg"
            Accessible.name: qsTr("Actions for %1").arg(model.name)
            onClicked: pcEntry.openActions()
        }

        Keys.onMenuPressed: {
            // We must use open() here so the menu is positioned on
            // the ItemDelegate and not where the mouse cursor is
            openActions()
        }

        Keys.onDeletePressed: {
            deletePcDialog.pcIndex = index
            deletePcDialog.pcName = model.name
            deletePcDialog.open()
        }
    }

    ErrorMessageDialog {
        id: errorDialog
    }

    SessionTakeoverDialog {
        id: authenticationTakeoverDialog
        workstationName: loginDialog.workstationName
        workstationAddress: loginDialog.workstationAddress
        onAccepted: computerModel.respondToAuthenticationTakeover(true)
        onRejected: computerModel.respondToAuthenticationTakeover(false)
    }

    HostTrustDialog {
        id: hostTrustDialog
        workstationName: loginDialog.workstationName
        workstationAddress: loginDialog.workstationAddress
        onAccepted: computerModel.respondToHostTrust(true)
        onRejected: computerModel.respondToHostTrust(false)
        onClosed: computerModel.respondToHostTrust(false)
    }

    NavigableDialog {
        id: loginDialog
        property int pcIndex: -1
        property string retryUsername: ""
        property string signInError: ""
        property string publishedSessionUser: ""
        property bool pending: false
        title: qsTr("Sign in to workstation")
        acceptText: qsTr("Sign In")
        width: Math.min(430, parent.width - 24)
        modal: true
        closePolicy: Popup.CloseOnEscape
        standardButtons: Dialog.Ok | Dialog.Cancel

        onAboutToShow: {
            usernameField.text = retryUsername || computerModel.rememberedUsername(pcIndex)
            standardButton(Dialog.Ok).enabled = Qt.binding(function() { return !!usernameField.text.trim() && !!passwordField.text })
            passwordField.clear()
        }
        onOpened: {
            if (usernameField.text)
                passwordField.forceActiveFocus()
            else
                usernameField.forceActiveFocus()
        }
        onClosed: {
            usernameField.clear()
            passwordField.clear()
        }
        onAccepted: {
            if (usernameField.text && passwordField.text) {
                pending = true
                retryUsername = usernameField.text
                computerModel.authenticateComputer(pcIndex, usernameField.text,
                                                   passwordField.text)
            }
        }

        onRejected: { signInError = ""; retryUsername = "" }

        contentItem: PlankFormScroll {
            fieldSpacing: 8

            Label {
                text: qsTr("Use your workstation username and password.")
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            Label {
                text: qsTr("Username")
                color: theme.textSecondary
                Layout.fillWidth: true
            }
            PlankTextField {
                id: usernameField
                Layout.fillWidth: true
                focus: true
            }
            Label {
                text: qsTr("Password")
                color: theme.textSecondary
                Layout.fillWidth: true
                Layout.topMargin: 4
            }
            PlankTextField {
                id: passwordField
                echoMode: TextInput.Password
                Layout.fillWidth: true
                Keys.onReturnPressed: if (loginDialog.standardButton(Dialog.Ok).enabled) loginDialog.accept()
                Keys.onEnterPressed: if (loginDialog.standardButton(Dialog.Ok).enabled) loginDialog.accept()
            }
            Label {
                objectName: "signInError"
                visible: !!loginDialog.signInError
                text: loginDialog.signInError
                textFormat: Text.PlainText; wrapMode: Text.Wrap
                color: theme.danger
                Layout.fillWidth: true
            }
        }
    }

    NavigableDialog {
        id: editBookmarkDialog
        fillEditorHeight: true
        property int pcIndex: -1
        property string originalAddress: ""
        property string originalNickname: ""
        property int scalingIndex: 0
        property int hostLayoutIndex: 0
        property int hostDisplayPolicy: -1
        property int virtualMode1Index: 9
        property int virtualMode2Index: 1
        property var virtualModeChoices: ComputerManager.plankVirtualModeChoices()
        property int originalProfile: StreamingPreferences.PLANK_PROFILE_NVENC_HEVC_10BIT_444
        property int originalCaptureSource: StreamingPreferences.PLANK_CAPTURE_NVFBC_8BIT
        property var originalProfileBitratesKbps: []
        property var profileBitratesKbps: []
        title: qsTr("Edit bookmark")
        headingIcon: "qrc:/res/interface/bookmark.svg"
        showCloseButton: true
        acceptText: qsTr("Save bookmark")
        footerNote: qsTr("Applies to this bookmark")
        subtitle: originalNickname + " · " + originalAddress
        width: Math.min(720, parent.width - 32)
        dim: false
        modal: true
        closePolicy: Popup.CloseOnEscape
        standardButtons: Dialog.Ok | Dialog.Cancel

        function currentVideoProfile() {
            if (editEncodingProfile.currentIndex >= 0 &&
                    editEncodingProfile.currentIndex < editEncodingProfile.model.count) {
                return editEncodingProfile.model.get(
                            editEncodingProfile.currentIndex).val
            }
            return StreamingPreferences.PLANK_PROFILE_NVENC_HEVC_10BIT_444
        }

        function applyProfileBitrate() {
            var profile = currentVideoProfile()
            var saved = profileBitratesKbps[profile]
            editBitrateSlider.value = saved === undefined ?
                        StreamingPreferences.plankDefaultBitrateKbps(profile) : saved
        }

        function rememberProfileBitrate() {
            var values = []
            for (var i = 0; i < profileBitratesKbps.length; ++i) {
                values.push(profileBitratesKbps[i])
            }
            values[currentVideoProfile()] = Math.round(editBitrateSlider.value)
            profileBitratesKbps = values
        }

        function virtualModeSupported(mode) {
            return StreamingPreferences.plankVirtualModeSupportedForProfile(
                        mode, currentVideoProfile())
        }

        function ensureVirtualModesCompatible() {
            if (editCaptureSource.captureSource === 2) return
            var fallback = -1
            for (var i = 0; i < virtualModeChoices.length; ++i) {
                if (virtualModeChoices[i] === "4096\u00d72160") {
                    fallback = i
                    break
                }
            }
            if (fallback < 0) {
                return
            }
            if (!virtualModeSupported(virtualModeChoices[editVirtualMode1.currentIndex])) {
                editVirtualMode1.currentIndex = fallback
            }
            if (!virtualModeSupported(virtualModeChoices[editVirtualMode2.currentIndex])) {
                editVirtualMode2.currentIndex = fallback
            }
        }

        onAboutToShow: {
            if (ownerWindow) ownerWindow.editorSizeLocked = true
            hostDisplayPolicy = computerModel.plankHostDisplayPolicy(pcIndex)
            editAddressText.text = originalAddress
            editNicknameText.text = originalNickname
            editScalingChoice.currentIndex = scalingIndex
            editWindowMode.startWindowed = computerModel.plankStartWindowed(pcIndex)
            editClientDisplays.selection = computerModel.plankClientDisplays(pcIndex)
            editUsb.selected = computerModel.plankTangentPanels(pcIndex)
            editCaptureSource.selectCaptureSource(originalCaptureSource)
            editHostLayout.selectLayout(hostLayoutIndex)
            editVirtualMode1.currentIndex = virtualMode1Index
            editVirtualMode2.currentIndex = virtualMode2Index
            editEncodingProfile.selectProfile(originalProfile)
            var loadedBitrates = []
            for (var bitrateIndex = 0;
                 bitrateIndex < originalProfileBitratesKbps.length;
                 ++bitrateIndex) {
                loadedBitrates.push(originalProfileBitratesKbps[bitrateIndex])
            }
            profileBitratesKbps = loadedBitrates
            applyProfileBitrate()
            ensureVirtualModesCompatible()
            editPages.currentPage = 1
            standardButton(Dialog.Ok).enabled = Qt.binding(function() {
                return editAddressText.text.trim() !== "" &&
                       editNicknameText.text.trim() !== "" &&
                       editScalingChoice.currentIndex >= 0
            })
        }
        onOpened: editPages.forceActiveFocus()
        onClosed: {
            editAddressText.clear()
            editNicknameText.clear()
            hostDisplayPolicy = -1
            originalProfileBitratesKbps = []
            profileBitratesKbps = []
        }
        onAccepted: {
            if (!computerModel.editComputerBookmark(pcIndex,
                                                    editAddressText.text.trim(),
                                                    editNicknameText.text.trim(),
                                                    editScalingChoice.currentIndex,
                                                    editHostLayout.layoutChoice,
                                                    editVirtualMode1.currentIndex,
                                                    editVirtualMode2.currentIndex,
                                                    editEncodingProfile.model.get(
                                                        editEncodingProfile.currentIndex).val,
                                                    editCaptureSource.captureSource,
                                                    profileBitratesKbps,
                                                    editClientDisplays.selection, editUsb.selected,
                                                    editWindowMode.startWindowed)) {
                errorDialog.text = qsTr("Unable to update the workstation bookmark. Check the address and selected settings.")
                errorDialog.open()
            }
        }

        contentItem: PlankBookmarkPages {
            id: editPages
            formWidth: editBookmarkDialog.availableWidth
            showUsb: Qt.platform.os === "linux" && editCaptureSource.captureSource !== 2
            connectionFields: [
                Label {
                    text: qsTr("Address or hostname")
                    font.bold: true
                },
                PlankTextField {
                    id: editAddressText
                    Layout.fillWidth: true
                },
                Label {
                    text: qsTr("Bookmark name")
                    font.bold: true
                },
                PlankTextField {
                    id: editNicknameText
                    Layout.fillWidth: true
                }
            ]
            displayFields: [
                Label {
                    text: qsTr("Host display layout")
                    font.bold: true
                },
                PlankHostLayoutBox {
                    id: editHostLayout
                    Layout.fillWidth: true
                    formWidth: editBookmarkDialog.availableWidth
                    captureSource: editCaptureSource.captureSource
                    hostDisplayPolicy: editCaptureSource.hostDisplayPolicy >= 0 ? editCaptureSource.hostDisplayPolicy :
                        editAddressText.text.trim() === editBookmarkDialog.originalAddress.trim() ?
                            editBookmarkDialog.hostDisplayPolicy : -1
                },
                PlankBookmarkDisplayPreview {
                    id: editDisplayPreview
                    objectName: "editDisplayPreview"
                    Layout.fillWidth: true
                    active: editBookmarkDialog.visible && editPages.currentPage === 1
                    macHost: editCaptureSource.captureSource === 2
                    hostLayout: editHostLayout.layoutChoice
                    leftModeIndex: editVirtualMode1.currentIndex
                    rightModeIndex: editVirtualMode2.currentIndex
                    clientDisplays: editClientDisplays.selection
                    nativeScaling: editScalingChoice.currentIndex === 0
                    windowed: editWindowMode.startWindowed
                    physicalLayout: active && !macHost && hostLayout === 1 &&
                        editAddressText.text.trim() === editBookmarkDialog.originalAddress.trim() ?
                        computerModel.lastPhysicalDisplayLayout(editBookmarkDialog.pcIndex) : ({})
                },
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        visible: editCaptureSource.captureSource === 2 ? editHostLayout.layoutChoice === 1 : editHostLayout.layoutChoice >= 2
                        Label {
                            text: editCaptureSource.captureSource === 2 ? qsTr("Mac desktop resolution") : (editHostLayout.layoutChoice === 3 ? qsTr("Left display resolution") : qsTr("Virtual display resolution"))
                            font.bold: true
                        }
                        PlankComboBox {
                            id: editVirtualMode1
                            Layout.fillWidth: true
                            enabled: (editCaptureSource.captureSource === 2 ? editHostLayout.layoutChoice === 1 : editHostLayout.layoutChoice >= 2)
                            model: editBookmarkDialog.virtualModeChoices
                            delegate: ItemDelegate {
                                width: editVirtualMode1.width
                                text: modelData
                                enabled: editBookmarkDialog.virtualModeSupported(modelData)
                                highlighted: editVirtualMode1.highlightedIndex === index
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        visible: editCaptureSource.captureSource !== 2 && editHostLayout.layoutChoice === 3
                        Label {
                            text: qsTr("Right display resolution")
                            font.bold: true
                        }
                        PlankComboBox {
                            id: editVirtualMode2
                            visible: editCaptureSource.captureSource !== 2
                            Layout.fillWidth: true
                            enabled: editHostLayout.layoutChoice === 3
                            model: editBookmarkDialog.virtualModeChoices
                            delegate: ItemDelegate {
                                width: editVirtualMode2.width
                                text: modelData
                                enabled: editBookmarkDialog.virtualModeSupported(modelData)
                                highlighted: editVirtualMode2.highlightedIndex === index
                            }
                        }
                    }
                },
                Rectangle { Layout.fillWidth: true; Layout.topMargin: 8; Layout.bottomMargin: 6; height: 1; color: theme.borderSubtle },
                Label { text: qsTr("Client window"); font.bold: true },
                GridLayout {
                    Layout.fillWidth: true
                    columns: editPages.formWidth >= 560 ? 3 : 1
                    columnSpacing: 12
                    PlankClientDisplayBox {
                        id: editClientDisplays
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 1
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 1
                        Label {
                            text: qsTr("Scaling")
                            font.bold: true
                        }
                        PlankComboBox {
                            id: editScalingChoice
                            Layout.fillWidth: true
                            model: [qsTr("Native (1:1 pixels)"), qsTr("Scaled-Span")]
                        }
                    }
                    PlankWindowModeBox {
                        id: editWindowMode
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 1
                    }
                },
                Label {
                    Layout.fillWidth: true
                    text: editCaptureSource.captureSource === 2 ?
                        qsTr("Mac Hosts stream the prepared desktop resolution. The Client fits the picture to its window.") :
                        qsTr("Native streams the Host’s original pixels. Scaled-Span sizes the stream for the selected Client displays. Both fit the picture to the window.")
                    wrapMode: Text.Wrap
                    opacity: 0.72
                }
            ]
            videoFields: [
                Label { text: qsTr("Capture and encoding"); font.weight: Font.DemiBold },
                GridLayout {
                    Layout.fillWidth: true; columns: editPages.formWidth >= 490 ? 2 : 1; columnSpacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                        Label {
                            text: qsTr("Capture source")
                            font.bold: true
                        }
                        PlankCaptureSourceBox {
                            id: editCaptureSource
                            Layout.fillWidth: true
                            hostAddress: editAddressText.text
                            probingEnabled: editBookmarkDialog.visible
                            onCaptureSourceChanged: {
                                editHostLayout.selectLayout(0)
                                Qt.callLater(editBookmarkDialog.applyProfileBitrate)
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                        Label {
                            text: qsTr("Encoding profile")
                            font.bold: true
                        }
                        PlankEncodingProfileBox {
                            id: editEncodingProfile
                            Layout.fillWidth: true
                            visible: count !== 1
                            captureSource: editCaptureSource.captureSource
                            onActivated: {
                                editBookmarkDialog.applyProfileBitrate()
                                editBookmarkDialog.ensureVirtualModesCompatible()
                            }
                        }
                        Rectangle {
                            visible: editEncodingProfile.count === 1
                            Layout.fillWidth: true; implicitHeight: 42
                            color: theme.field; radius: 5; border.color: theme.border
                            Label {
                                anchors.fill: parent; anchors.margins: 7
                                text: editEncodingProfile.currentText; textFormat: Text.PlainText; wrapMode: Text.Wrap
                                verticalAlignment: Text.AlignVCenter; color: theme.textPrimary; font.pixelSize: 12
                            }
                        }
                    }
                },
                Rectangle { Layout.fillWidth: true; Layout.topMargin: 8; Layout.bottomMargin: 6; height: 1; color: theme.borderSubtle },
                PlankBitrateControl {
                    id: editBitrateSlider
                    Layout.fillWidth: true
                    from: StreamingPreferences.plankBitrateMinimumKbps()
                    to: StreamingPreferences.plankBitrateMaximumKbps()
                    stepSize: StreamingPreferences.plankBitrateStepKbps()
                    onMoved: editBookmarkDialog.rememberProfileBitrate()
                },
                Label {
                    Layout.fillWidth: true
                    text: qsTr("Saved independently for each encoding profile. Toolbar adjustments apply only to the active session.")
                    wrapMode: Text.Wrap
                    opacity: 0.72
                }
            ]
            usbFields: [
                PlankUsbForwarding {
                    id: editUsb
                    objectName: "editUsbForwarding"
                    inventoryActive: editBookmarkDialog.visible && editPages.currentPage === 3 && editPages.showUsb
                    onInventoryRequested: updateInventory(ComputerManager.localTangentPanels(selected))
                    visible: Qt.platform.os === "linux" && editCaptureSource.captureSource !== 2
                    Layout.fillWidth: true
                }
            ]
        }
    }

    NavigableMessageDialog {
        id: deletePcDialog
        // don't allow edits to the rest of the window while open
        property int pcIndex : -1
        property string pcName : ""
        text: qsTr("Are you sure you want to remove '%1'?").arg(pcName)
        standardButtons: Dialog.Yes | Dialog.No

        onAccepted: {
            computerModel.deleteComputer(pcIndex)
        }
    }

    NavigableDialog {
        id: renamePcDialog
        property string label: qsTr("Enter the new name for this PC:")
        property string originalName
        property int pcIndex : -1;

        standardButtons: Dialog.Ok | Dialog.Cancel

        onOpened: {
            // Force keyboard focus on the textbox so keyboard navigation works
            editText.forceActiveFocus()
        }

        onClosed: {
            editText.clear()
        }

        onAccepted: {
            if (editText.text) {
                computerModel.renameComputer(pcIndex, editText.text)
            }
        }

        contentItem: PlankFormScroll {
            Label {
                text: renamePcDialog.label
                font.bold: true
            }

            PlankTextField {
                id: editText
                placeholderText: renamePcDialog.originalName
                Layout.fillWidth: true
                focus: true

                Keys.onReturnPressed: {
                    renamePcDialog.accept()
                }

                Keys.onEnterPressed: {
                    renamePcDialog.accept()
                }
            }
        }
    }

    ScrollBar.vertical: ScrollBar {}
}
