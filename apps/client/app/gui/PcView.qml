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
    readonly property int sideMargin: theme.spaceLarge
    cellWidth: width
    cellHeight: 84
    flickableDirection: Flickable.VerticalFlick
    boundsBehavior: Flickable.OvershootBounds
    clip: true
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
        computerModel?.clearRelayWake()
        ComputerManager.computerAddCompleted.disconnect(addComplete)
    }

    function authenticationComplete(error, pcIndex, signInDenied)
    {
        displayWaitDialog.close()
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
            errorDialog.present(qsTr("Unable to connect"), error, loginDialog)
        } else {
            launchPlankDesktop(pcIndex)
        }
    }

    function launchPlankDesktop(pcIndex)
    {
        var session = computerModel.createSessionForPlankDesktop(pcIndex)
        if (session === null) {
            errorDialog.present(qsTr("Unable to connect"), qsTr("The workstation did not provide its Desktop session."), loginDialog)
            return
        }

        var component = Qt.createComponent("StreamSegue.qml")
        var segue = component.createObject(stackView, {
                                               "appName": qsTr("Desktop"),
                                               "session": session,
                                               "isResume": false,
                                               "bookmarkName": loginDialog.workstationName,
                                               "bookmarkAddress": loginDialog.workstationAddress,
                                               "macHost": loginDialog.macHost,
                                               "publishedSessionUser": loginDialog.publishedSessionUser
                                           })
        stackView.push(segue)
    }

    function addComplete(success)
    {
        if (!success) {
            errorDialog.present(qsTr("Couldn’t save bookmark"), qsTr("Unable to connect to the specified PC."))
        }
    }

    function createModel()
    {
        var model = Qt.createQmlObject('import ComputerModel 1.0; ComputerModel {}', parent, '')
        model.initialize(ComputerManager)
        model.authenticationCompleted.connect(authenticationComplete)
        model.displayPreparationPending.connect(function() {
            if (loginDialog.pending) displayWaitDialog.open()
        })
        model.authenticationTakeoverRequested.connect(function(user) {
            displayWaitDialog.close()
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
            displayWaitDialog.close()
            loginDialog.pending = false
            loginDialog.retryUsername = ""
            authenticationTakeoverDialog.close()
            hostTrustDialog.close()
            loginDialog.close()
        })
        model.relayWakeFailed.connect(function(error) {
            errorDialog.present(qsTr("Wake request failed"), error, pcGrid.wakeTarget)
        })
        return model
    }

    Label {
        parent: pcGrid
        anchors.centerIn: parent
        width: Math.max(0, parent.width - 2 * pcGrid.sideMargin)
        visible: pcGrid.count === 0
        text: qsTr("Add a bookmark with the workstation’s hostname or IP address.")
        color: theme.textSecondary
        font.pointSize: 15
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
    }

    model: computerModel

    property var wakeTarget: null

    PlankWakeNotice {
        id: wakeNotice
        // Anchor to the viewport so scrolling or recycling a row leaves the notice visible.
        parent: pcGrid
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: theme.spaceMedium
        width: Math.min(480, Math.max(0, parent.width - 2 * pcGrid.sideMargin))
        z: 2
        feedback: computerModel?.relayWake ?? ({})
        onDismissed: computerModel?.clearRelayWake()
    }

    delegate: PlankBookmarkRow {
        id: pcEntry
        required property var model
        required property int index
        width: pcGrid.cellWidth
        height: pcGrid.cellHeight
        grid: pcGrid
        workstation: model
        enabled: !loginDialog.pending
        wakeEnabled: pcGrid.computerModel.relayWakeEnabled
        wakePending: wakeNotice.pending

        property alias pcContextMenu: pcContextMenuLoader.item
        function openActions() {
            pcContextMenu.popup(actionAnchor, actionAnchor.width - pcContextMenu.width, actionAnchor.height)
        }
        function confirmRemoval() {
            deletePcDialog.pcIndex = index
            deletePcDialog.workstationName = model.name
            deletePcDialog.workstationAddress = model.address || ""
            deletePcDialog.macHost = model.macHost
            deletePcDialog.workstationOnline = model.online
            deletePcDialog.workstationChecking = model.statusUnknown
            deletePcDialog.inSession = model.inSession
            deletePcDialog.sessionUser = model.sessionUser || ""
            deletePcDialog.open()
        }
        onActionsRequested: openActions()
        onWakeRequested: {
            if (!canWake || wakePending) return
            // The row can be recycled while a request is outstanding.
            pcGrid.wakeTarget = { workstationName: model.name, workstationAddress: model.address,
                                  macHost: model.macHost }
            pcGrid.computerModel.requestRelayWake(index)
        }

        Loader {
            id: pcContextMenuLoader
            active: true
            sourceComponent: NavigableMenu {
                id: pcContextMenu
                MenuItem {
                    enabled: false
                    implicitHeight: 40
                    contentItem: RowLayout {
                        Label { text: qsTr("PC status"); color: theme.soft; font.pixelSize: 14; Layout.fillWidth: true }
                        Label { text: pcEntry.statusText; textFormat: Text.PlainText; color: theme.textPrimary; elide: Text.ElideRight; font.pixelSize: 14; Layout.maximumWidth: 145 }
                    }
                }
                NavigableMenuItem {
                    parentMenu: pcContextMenu
                    text: qsTr("Wake PC")
                    icon.source: "qrc:/res/interface/power.svg"
                    visible: pcEntry.canWake
                    enabled: visible && !pcEntry.wakePending
                    onTriggered: pcEntry.wakeRequested()
                }
                NavigableMenuItem {
                    parentMenu: pcContextMenu
                    objectName: "editBookmarkAction"
                    text: qsTr("Edit bookmark…")
                    icon.source: "qrc:/res/interface/pencil.svg"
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
                    text: qsTr("Delete…")
                    icon.source: "qrc:/res/interface/trash-2.svg"
                    onTriggered: pcEntry.confirmRemoval()
                }
            }
        }

        onClicked: {
            if (model.online) {
                loginDialog.macHost = model.macHost
                loginDialog.inSession = model.inSession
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

        onPressAndHold: pcContextMenu.popup()

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton
            onClicked: pcEntry.openActions()
        }
        Keys.onMenuPressed: openActions()
        Keys.onDeletePressed: confirmRemoval()
    }

    ErrorMessageDialog {
        id: errorDialog
        function present(heading, message, target) {
            title = heading
            text = message
            workstationName = target?.workstationName || ""
            workstationAddress = target?.workstationAddress || ""
            macHost = !!target?.macHost
            open()
        }
    }

    MacDisplayWaitDialog {
        id: displayWaitDialog
        workstationName: loginDialog.workstationName
        workstationAddress: loginDialog.workstationAddress
        inSession: loginDialog.inSession
        sessionUser: loginDialog.publishedSessionUser
        onRejected: computerModel.cancelDisplayPreparation()
    }

    SessionTakeoverDialog {
        id: authenticationTakeoverDialog
        workstationName: loginDialog.workstationName
        workstationAddress: loginDialog.workstationAddress
        macHost: true
        onAccepted: computerModel.respondToAuthenticationTakeover(true)
        onRejected: computerModel.respondToAuthenticationTakeover(false)
    }

    HostTrustDialog {
        id: hostTrustDialog
        workstationName: loginDialog.workstationName
        workstationAddress: loginDialog.workstationAddress
        macHost: loginDialog.macHost
        onAccepted: computerModel.respondToHostTrust(true)
        onRejected: computerModel.respondToHostTrust(false)
        onClosed: computerModel.respondToHostTrust(false)
    }

    NavigableDialog {
        id: loginDialog
        property int pcIndex: -1
        property string retryUsername: ""
        property string signInError: ""
        property alias publishedSessionUser: loginDialog.sessionUser
        property bool pending: false
        title: qsTr("Sign in to workstation")
        acceptText: qsTr("Sign In")
        showWorkstationStatus: true
        headingRule: false
        width: Math.min(474, parent.width - 24)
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
                text: qsTr("Username")
                color: theme.detail
                font.pixelSize: 16
                Layout.fillWidth: true
            }
            PlankTextField {
                id: usernameField
                Layout.fillWidth: true
                Accessible.name: qsTr("Username")
                focus: true
            }
            Label {
                text: qsTr("Password")
                color: theme.detail
                font.pixelSize: 16
                Layout.fillWidth: true
                Layout.topMargin: 10
            }
            PlankTextField {
                id: passwordField
                echoMode: TextInput.Password
                Layout.fillWidth: true
                Accessible.name: qsTr("Password")
                Keys.onReturnPressed: if (loginDialog.standardButton(Dialog.Ok).enabled) loginDialog.accept()
                Keys.onEnterPressed: if (loginDialog.standardButton(Dialog.Ok).enabled) loginDialog.accept()
            }
            RowLayout {
                visible: !!loginDialog.signInError
                Layout.fillWidth: true
                Layout.topMargin: 5
                spacing: 10
                PlankStatusDot {
                    tone: theme.danger
                    Layout.alignment: Qt.AlignTop
                    Layout.topMargin: 6
                }
                Label {
                    objectName: "signInError"
                    text: loginDialog.signInError
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.pixelSize: 16
                    color: theme.textPrimary
                    Layout.fillWidth: true
                }
            }
        }
    }

    NavigableDialog {
        id: editBookmarkDialog
        bookmarkEditor: true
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
        headingIcon: "qrc:/res/interface/pencil.svg"
        showCloseButton: true
        acceptText: qsTr("Save bookmark")
        subtitle: originalNickname + " · " + originalAddress
        width: Math.min(744, parent.width - 32)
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
                errorDialog.present(qsTr("Couldn’t save bookmark"),
                                    qsTr("Check the workstation address and selected settings, then try again."))
            }
        }

        contentItem: PlankBookmarkPages {
            id: editPages
            showUsb: Qt.platform.os === "linux" && editCaptureSource.captureSource !== 2
            connectionFields: [
                Label {
                    text: qsTr("Address or hostname")
                    font.pixelSize: 16; color: theme.detail
                },
                PlankTextField {
                    id: editAddressText
                    Layout.fillWidth: true
                },
                Label {
                    text: qsTr("Bookmark name")
                    font.pixelSize: 16; color: theme.detail
                },
                PlankTextField {
                    id: editNicknameText
                    Layout.fillWidth: true
                }
            ]
            displayFields: [
                PlankSection {
                    title: qsTr("Host display layout")
                    symbol: "layers"
                    compact: true
                    Layout.fillWidth: true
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
                            font.pixelSize: 16; color: theme.detail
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
                            font.pixelSize: 16; color: theme.detail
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
                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= 560 ? 3 : 1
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
                            font.pixelSize: 16; color: theme.detail
                        }
                        PlankScalingBox {
                            id: editScalingChoice
                            Layout.fillWidth: true
                            macHost: editCaptureSource.captureSource === 2
                        }
                    }
                    PlankWindowModeBox {
                        id: editWindowMode
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 1
                    }
                }
            ]
            videoFields: [
                GridLayout {
                    Layout.fillWidth: true; columns: width >= 608 ? 2 : 1; columnSpacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.preferredWidth: 40; Layout.alignment: Qt.AlignTop
                        Label {
                            text: qsTr("Capture source")
                            font.pixelSize: 16; color: theme.detail
                        }
                        PlankCaptureSourceBox {
                            id: editCaptureSource
                            Layout.fillWidth: true
                            hostAddress: editAddressText.text
                            probingEnabled: editBookmarkDialog.visible
                            onCaptureSourceChanged: Qt.callLater(editBookmarkDialog.applyProfileBitrate)
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.preferredWidth: 60; Layout.alignment: Qt.AlignTop
                        Label {
                            text: qsTr("Encoding profile")
                            font.pixelSize: 16; color: theme.detail
                        }
                        PlankEncodingProfileBox {
                            id: editEncodingProfile
                            Layout.fillWidth: true
                            captureSource: editCaptureSource.captureSource
                            onActivated: {
                                editBookmarkDialog.applyProfileBitrate()
                                editBookmarkDialog.ensureVirtualModesCompatible()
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
                    text: qsTr("Toolbar adjustments apply only to the active session.")
                    wrapMode: Text.Wrap
                    color: theme.detail
                    font.pixelSize: 16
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
        title: qsTr("Remove bookmark?")
        text: qsTr("Remove “%1” from your bookmarks?").arg(workstationName)
        acceptButtonText: qsTr("Remove")
        rejectButtonText: qsTr("Cancel")
        showWorkstationStatus: true
        standardButtons: Dialog.Yes | Dialog.No

        onAccepted: {
            computerModel.deleteComputer(pcIndex)
        }
    }

    ScrollBar.vertical: ScrollBar {}
}
