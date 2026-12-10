import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import QtQuick.Window 2.2
import QtQuick.Controls.Material 2.2

import ComputerManager 1.0
import StreamingPreferences 1.0
import SystemProperties 1.0

PlankLauncherWindow {
    property bool pollingActive: false

    id: window
    title: Qt.application.displayName
    width: Math.min(1040, Screen.desktopAvailableWidth)
    height: minimumHeight
    minimumWidth: Math.min(550, Screen.desktopAvailableWidth)
    minimumHeight: Math.min(440, heightLimit || Screen.height)
    readonly property var bookmarkPage: stackView.depth > 1 ? stackView.get(0) : stackView.currentItem
    property real preferredEditorHeight: 0
    property bool editorSizeLocked: false
    property bool launcherMeasured: false
    onScreenChanged: editorSizeLocked = false
    onFontChanged: editorSizeLocked = false
    // Once the editor opens, its draft and previously visited tabs have their
    // own layout history. Keep the startup measurement at this width and font.
    Binding {
        target: window
        property: "preferredEditorHeight"
        when: !window.editorSizeLocked && !addPcDialog.visible
        value: addPages.implicitHeight + addPcDialog.topPadding + addPcDialog.bottomPadding +
               Math.max(addPcDialog.header.implicitHeight, window.bookmarkPage?.editorHeaderHeight ?? 0) +
               addPcDialog.footer.implicitHeight + 2 * (addPcDialog.spacing + addPcDialog.verticalMargin)
        restoreMode: Binding.RestoreNone
    }
    // Preferences occupies the launcher page directly. Only the bookmark editor
    // needs the space for a dialog title, tabs and Save/Cancel.
    pageContentHeight: runConfigChecks && launcherMeasured ? Math.max(bookmarkPage?.bookmarkListHeight ?? 0,
        preferencesLoader.item?.implicitHeight ?? 0, preferredEditorHeight) : 0

    Loader {
        id: preferencesLoader
        active: runConfigChecks
        visible: false
        width: stackView.width
        height: stackView.height
        source: "qrc:/gui/SettingsView.qml"
    }

    PlankTheme {
        id: theme
    }

    Material.theme: Material.Dark
    Material.background: theme.canvas
    Material.foreground: theme.textPrimary
    Material.primary: theme.chrome
    Material.accent: theme.accent

    Component.onCompleted: Qt.callLater(openLauncher)
    function openLauncher() {
        addPages.measureForms()
        launcherMeasured = true
        fitContents()
        // The PLANK launcher is always a normal desktop window.
        window.show()

        // Display any modal dialogs for configuration warnings
        if (SystemProperties.isWow64) {
            wow64Dialog.open()
        }
        else if (SystemProperties.hardwareCapabilityKnown && !SystemProperties.hasHardwareAcceleration) {
            if (SystemProperties.isRunningXWayland) {
                xWaylandDialog.open()
            }
            else {
                noHwDecoderDialog.open()
            }
        }

    }
  
    // ToolTip is an attached property and must be hosted on an Item rather
    // than directly on ApplicationWindow under Qt 6.10.
    Item {
        visible: false
        width: 0
        height: 0

        Text {
            id: tooltipTextLayoutHelper
            visible: false
            font: ToolTip.toolTip.font
            text: ToolTip.toolTip.text
        }

        ToolTip.toolTip.contentWidth: Math.min(tooltipTextLayoutHelper.width, 400)
    }

    function goBack() {
        stackView.pop()
    }

    StackView {
        id: stackView
        initialItem: initialView
        anchors.fill: parent
        focus: true

        onCurrentItemChanged: {
            // Ensure focus travels to the next view when going back
            if (currentItem) {
                currentItem.forceActiveFocus()
            }
        }

        Keys.onEscapePressed: {
            if (depth > 1) {
                goBack()
            }
            else {
                quitConfirmationDialog.open()
            }
        }

        Keys.onBackPressed: {
            if (depth > 1) {
                goBack()
            }
            else {
                quitConfirmationDialog.open()
            }
        }

        Keys.onMenuPressed: {
            settingsButton.clicked()
        }

    }

    // This timer keeps us polling for 5 minutes of inactivity
    // to allow the user to work with Moonlight on a second display
    // while dealing with configuration issues. This will ensure
    // machines come online even if the input focus isn't on Moonlight.
    Timer {
        id: inactivityTimer
        interval: 5 * 60000
        onTriggered: {
            if (!active && pollingActive) {
                ComputerManager.stopPollingAsync()
                pollingActive = false
            }
        }
    }

    onVisibleChanged: {
        // When we become invisible while streaming is going on,
        // stop polling immediately.
        if (!visible) {
            inactivityTimer.stop()

            if (pollingActive) {
                ComputerManager.stopPollingAsync()
                pollingActive = false
            }
        }
        else if (active) {
            // When we become visible and active again, start polling
            inactivityTimer.stop()

            // Restart polling if it was stopped
            if (!pollingActive) {
                ComputerManager.startPolling()
                pollingActive = true
            }
        }
    }

    onActiveChanged: {
        if (active) {
            // Stop the inactivity timer
            inactivityTimer.stop()

            // Restart polling if it was stopped
            if (!pollingActive) {
                ComputerManager.startPolling()
                pollingActive = true
            }
        }
        else {
            // Start the inactivity timer to stop polling
            // if focus does not return within a few minutes.
            inactivityTimer.restart()
        }
    }

    // Workaround for lack of instanceof in Qt 5.9.
    //
    // Based on https://stackoverflow.com/questions/13923794/how-to-do-a-is-a-typeof-or-instanceof-in-qml
    function qmltypeof(obj, className) { // QtObject, string -> bool
        if (obj === null || obj === undefined) {
            return false
        }
        // className plus "(" is the class instance without modification
        // className plus "_QML" is the class instance with user-defined properties
        var str = obj.toString();
        return str.startsWith(className + "(") || str.startsWith(className + "_QML");
    }

    header: ToolBar {
        id: toolBar
        height: 56

        background: Rectangle {
            color: theme.chrome

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: theme.borderSubtle
            }
        }

        RowLayout {
            spacing: theme.spaceSmall
            anchors.leftMargin: theme.spaceMedium
            anchors.rightMargin: theme.spaceMedium
            anchors.fill: parent

            NavigableToolButton {
                id: backButton
                // Only make the button visible if the user has navigated somewhere.
                visible: stackView.depth > 1

                iconSource: "qrc:/res/interface/arrow-left.svg"
                Accessible.name: qsTr("Back")

                onClicked: goBack()

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }
            }

            Image {
                source: "qrc:/res/plank-logo.png"
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                fillMode: Image.PreserveAspectFit
                mipmap: true
            }
            Label { text: "PLANK"; color: theme.textPrimary; font.bold: true; font.letterSpacing: 0.6 }
            Label { text: qsTr("Client"); color: theme.textPrimary }
            PlankVersionButton {
                Layout.maximumWidth: window.width < 740 ? Math.min(implicitWidth, 106) : implicitWidth
                version: SystemProperties.plankVersionString
                changelog: SystemProperties.plankChangelog
            }
            Item { Layout.fillWidth: true }
            PlankInternetStatus {
                monitor: internetConnectivity
            }

            NavigableToolButton {
                id: addPcButton
                visible: qmltypeof(stackView.currentItem, "PcView")

                iconSource: "qrc:/res/interface/plus.svg"
                Accessible.name: qsTr("Add workstation bookmark")

                ToolTip.delay: 1000
                ToolTip.timeout: 3000
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Add PC manually") + (newPcShortcut.nativeText ? (" ("+newPcShortcut.nativeText+")") : "")

                Shortcut {
                    id: newPcShortcut
                    sequences: [StandardKey.New]
                    onActivated: addPcButton.clicked()
                }

                onClicked: {
                    addPcDialog.open()
                }

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }
            }

            NavigableToolButton {
                id: settingsButton

                iconSource: "qrc:/res/interface/sliders-horizontal.svg"
                visible: stackView.depth === 1
                Accessible.name: qsTr("Preferences")

                onClicked: if (preferencesLoader.item && stackView.currentItem !== preferencesLoader.item)
                    stackView.push(preferencesLoader.item)

                Keys.onDownPressed: {
                    stackView.currentItem.forceActiveFocus(Qt.TabFocus)
                }

                Shortcut {
                    id: settingsShortcut
                    sequences: [StandardKey.Preferences]
                    onActivated: settingsButton.clicked()
                }

                ToolTip.delay: 1000
                ToolTip.timeout: 3000
                ToolTip.visible: hovered
                ToolTip.text: qsTr("Settings") + (settingsShortcut.nativeText ? (" ("+settingsShortcut.nativeText+")") : "")
            }
        }
    }

    ErrorMessageDialog {
        id: noHwDecoderDialog
        text: qsTr("No functioning hardware accelerated video decoder was detected by PLANK. " +
                   "Your streaming performance may be severely degraded in this configuration.")
    }

    ErrorMessageDialog {
        id: xWaylandDialog
        text: qsTr("Hardware acceleration doesn't work on XWayland. Continuing on XWayland may result in poor streaming performance. " +
                   "Try running with QT_QPA_PLATFORM=wayland or switch to X11.")
    }

    NavigableMessageDialog {
        id: wow64Dialog
        standardButtons: Dialog.Ok
        text: qsTr("This PLANK build isn't optimized for your PC. Please install the '%1' PLANK package for the best streaming performance.").arg(SystemProperties.friendlyNativeArchName)
    }

    // This dialog appears when quitting via keyboard.
    NavigableMessageDialog {
        id: quitConfirmationDialog
        standardButtons: Dialog.Yes | Dialog.No
        text: qsTr("Are you sure you want to quit?")
        // For keyboard navigation
        onAccepted: Qt.quit()
    }

    // HACK: This belongs in StreamSegue but keeping a dialog around after the parent
    // dies can trigger bugs in Qt 5.12 that cause the app to crash. For now, we will
    // host this dialog in a QML component that is never destroyed.
    //
    // To repro: Start a stream, cut the network connection to trigger the "Connection
    // terminated" dialog, wait until the app grid times out back to the PC grid, then
    // try to dismiss the dialog.
    ErrorMessageDialog {
        id: streamSegueErrorDialog

        property bool quitAfter: false
        property bool transferred: false
        title: transferred ? qsTr("Session transferred") : qsTr("Connection ended")
        imageSrc: transferred ? "" : "qrc:/res/baseline-error_outline-24px.svg"
        acceptText: transferred ? qsTr("Back to workstations") : qsTr("OK")

        onClosed: {
            if (quitAfter) {
                Qt.quit()
            }

            // StreamSegue assumes its dialog will be re-created each time we
            // start streaming, so fake it by wiping out the text each time.
            text = ""
            transferred = false
            workstationName = ""
            workstationAddress = ""
        }
    }

    NavigableDialog {
        id: addPcDialog
        fillEditorHeight: true
        title: qsTr("Add bookmark")
        headingIcon: "qrc:/res/interface/bookmark.svg"
        showCloseButton: true
        acceptText: qsTr("Save bookmark")
        footerNote: qsTr("Applies to this bookmark")
        modal: true
        closePolicy: Popup.CloseOnEscape
        property var virtualModeChoices: ComputerManager.plankVirtualModeChoices()
        property var profileBitratesKbps: []

        // Give both connection fields enough room for real hostnames while
        // keeping the dialog inside smaller launcher windows. The dialog still
        // blocks the launcher, but it must not wash out the UI behind it.
        width: Math.min(720, parent.width - 32)
        onWidthChanged: {
            window.editorSizeLocked = false
            if (window.launcherMeasured && !visible) Qt.callLater(addPages.measureForms)
        }
        dim: false

        function suggestedNickname(address) {
            var value = address.trim()
            if (value === "" || value.charAt(0) === "[" || /^\d{1,3}(\.\d{1,3}){3}(:\d+)?$/.test(value)) {
                return ""
            }
            return value.split(":")[0].split(".")[0]
        }

        function currentVideoProfile() {
            if (addEncodingProfile.currentIndex >= 0 &&
                    addEncodingProfile.currentIndex < addEncodingProfile.model.count) {
                return addEncodingProfile.model.get(
                            addEncodingProfile.currentIndex).val
            }
            return StreamingPreferences.PLANK_PROFILE_NVENC_HEVC_10BIT_444
        }

        function applyProfileBitrate() {
            var profile = currentVideoProfile()
            var saved = profileBitratesKbps[profile]
            addBitrateSlider.value = saved === undefined ?
                        StreamingPreferences.plankDefaultBitrateKbps(profile) : saved
        }

        function rememberProfileBitrate() {
            var values = []
            for (var i = 0; i < profileBitratesKbps.length; ++i) {
                values.push(profileBitratesKbps[i])
            }
            values[currentVideoProfile()] = Math.round(addBitrateSlider.value)
            profileBitratesKbps = values
        }

        function virtualModeSupported(mode) {
            return StreamingPreferences.plankVirtualModeSupportedForProfile(
                        mode, currentVideoProfile())
        }

        function ensureVirtualModesCompatible() {
            if (addCaptureSource.captureSource === 2) return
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
            if (!virtualModeSupported(virtualModeChoices[addVirtualMode1.currentIndex])) {
                addVirtualMode1.currentIndex = fallback
            }
            if (!virtualModeSupported(virtualModeChoices[addVirtualMode2.currentIndex])) {
                addVirtualMode2.currentIndex = fallback
            }
        }

        standardButtons: Dialog.Ok | Dialog.Cancel

        onAboutToShow: window.editorSizeLocked = true
        onOpened: {
            addPages.currentPage = 0
            // Force keyboard focus on the textbox so keyboard navigation works
            addressText.forceActiveFocus()
            profileBitratesKbps =
                    StreamingPreferences.plankDefaultProfileBitratesKbps()
            applyProfileBitrate()
            standardButton(Dialog.Ok).enabled = Qt.binding(function() {
                return addressText.text.trim() !== "" && nicknameText.text.trim() !== ""
            })
        }

        onClosed: {
            addressText.clear()
            nicknameText.clear()
            nicknameText.manuallyEdited = false
            addHostLayout.selectLayout(0)
            addVirtualMode1.currentIndex = 9
            addVirtualMode2.currentIndex = 1
            addScalingChoice.currentIndex = 0
            addWindowMode.startWindowed = false
            addClientDisplays.selection = "current"
            addUsb.selected = ({})
            addCaptureSource.selectCaptureSource(0)
            addEncodingProfile.currentIndex = 0
            profileBitratesKbps = []
        }

        onAccepted: {
            if (addressText.text && nicknameText.text) {
                ComputerManager.addNewHostManually(addressText.text.trim(),
                                                   nicknameText.text.trim(),
                                                   addHostLayout.layoutChoice,
                                                   addVirtualMode1.currentIndex,
                                                   addVirtualMode2.currentIndex,
                                                   addScalingChoice.currentIndex,
                                                   addEncodingProfile.model.get(
                                                       addEncodingProfile.currentIndex).val,
                                                   addCaptureSource.captureSource,
                                                   profileBitratesKbps,
                                                   addClientDisplays.selection, addUsb.selected,
                                                   addWindowMode.startWindowed)
            }
        }

        contentItem: PlankBookmarkPages {
            id: addPages
            formWidth: addPcDialog.availableWidth
            showUsb: Qt.platform.os === "linux" && addCaptureSource.captureSource !== 2
            connectionFields: [
                Label {
                    text: qsTr("Address or hostname")
                    font.bold: true
                },
                PlankTextField {
                    id: addressText
                    Layout.fillWidth: true
                    focus: true

                    onTextEdited: {
                        if (!nicknameText.manuallyEdited) {
                            nicknameText.text = addPcDialog.suggestedNickname(text)
                        }
                    }

                    Keys.onReturnPressed: nicknameText.forceActiveFocus()
                    Keys.onEnterPressed: nicknameText.forceActiveFocus()
                },
                Label {
                    text: qsTr("Bookmark name")
                    font.bold: true
                },
                PlankTextField {
                    id: nicknameText
                    property bool manuallyEdited: false

                    Layout.fillWidth: true

                    onTextEdited: manuallyEdited = true

                    Keys.onReturnPressed: {
                        if (addressText.text && text) {
                            addPcDialog.accept()
                        }
                    }

                    Keys.onEnterPressed: {
                        if (addressText.text && text) {
                            addPcDialog.accept()
                        }
                    }
                }
            ]
            displayFields: [
                Label {
                    text: qsTr("Host display layout")
                    font.bold: true
                },
                PlankHostLayoutBox {
                    id: addHostLayout
                    Layout.fillWidth: true
                    formWidth: addPcDialog.availableWidth
                    captureSource: addCaptureSource.captureSource
                    hostDisplayPolicy: addCaptureSource.hostDisplayPolicy
                },
                PlankBookmarkDisplayPreview {
                    id: addDisplayPreview
                    objectName: "addDisplayPreview"
                    Layout.fillWidth: true
                    active: addPcDialog.visible && addPages.currentPage === 1
                    macHost: addCaptureSource.captureSource === 2
                    hostLayout: addHostLayout.layoutChoice
                    leftModeIndex: addVirtualMode1.currentIndex
                    rightModeIndex: addVirtualMode2.currentIndex
                    clientDisplays: addClientDisplays.selection
                    nativeScaling: addScalingChoice.currentIndex === 0
                    windowed: addWindowMode.startWindowed
                },
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        // Measure the tallest selectable form before showing the launcher.
                        visible: !addPcDialog.visible || (addCaptureSource.captureSource === 2 ?
                            addHostLayout.layoutChoice === 1 : addHostLayout.layoutChoice >= 2)
                        Label {
                            text: addCaptureSource.captureSource === 2 ? qsTr("Mac desktop resolution") : (addHostLayout.layoutChoice === 3 ? qsTr("Left display resolution") : qsTr("Virtual display resolution"))
                            font.bold: true
                        }
                        PlankComboBox {
                            id: addVirtualMode1
                            Layout.fillWidth: true
                            enabled: (addCaptureSource.captureSource === 2 ? addHostLayout.layoutChoice === 1 : addHostLayout.layoutChoice >= 2)
                            currentIndex: 9
                            model: addPcDialog.virtualModeChoices
                            delegate: ItemDelegate {
                                width: addVirtualMode1.width
                                text: modelData
                                enabled: addPcDialog.virtualModeSupported(modelData)
                                highlighted: addVirtualMode1.highlightedIndex === index
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        visible: !addPcDialog.visible || (addCaptureSource.captureSource !== 2 && addHostLayout.layoutChoice === 3)
                        Label {
                            text: qsTr("Right display resolution")
                            font.bold: true
                        }
                        PlankComboBox {
                            id: addVirtualMode2
                            visible: addCaptureSource.captureSource !== 2
                            Layout.fillWidth: true
                            enabled: addHostLayout.layoutChoice === 3
                            currentIndex: 1
                            model: addPcDialog.virtualModeChoices
                            delegate: ItemDelegate {
                                width: addVirtualMode2.width
                                text: modelData
                                enabled: addPcDialog.virtualModeSupported(modelData)
                                highlighted: addVirtualMode2.highlightedIndex === index
                            }
                        }
                    }
                },
                Rectangle { Layout.fillWidth: true; Layout.topMargin: 8; Layout.bottomMargin: 6; height: 1; color: theme.borderSubtle },
                Label { text: qsTr("Client window"); font.bold: true },
                GridLayout {
                    Layout.fillWidth: true
                    columns: addPages.formWidth >= 560 ? 3 : 1
                    columnSpacing: 12
                    PlankClientDisplayBox {
                        id: addClientDisplays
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
                            id: addScalingChoice
                            Layout.fillWidth: true
                            currentIndex: 0
                            model: [qsTr("Native (1:1 pixels)"), qsTr("Scaled-Span")]
                        }
                    }
                    PlankWindowModeBox {
                        id: addWindowMode
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.preferredWidth: 1
                    }
                },
                Label {
                    Layout.fillWidth: true
                    text: addCaptureSource.captureSource === 2 ?
                        qsTr("Mac Hosts stream the prepared desktop resolution. The Client fits the picture to its window.") :
                        qsTr("Native streams the Host’s original pixels. Scaled-Span sizes the stream for the selected Client displays. Both fit the picture to the window.")
                    wrapMode: Text.Wrap
                    opacity: 0.72
                }
            ]
            videoFields: [
                Label { text: qsTr("Capture and encoding"); font.weight: Font.DemiBold },
                GridLayout {
                    Layout.fillWidth: true; columns: addPages.formWidth >= 490 ? 2 : 1; columnSpacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true; Layout.preferredWidth: 1; Layout.alignment: Qt.AlignTop
                        Label {
                            text: qsTr("Capture source")
                            font.bold: true
                        }
                        PlankCaptureSourceBox {
                            id: addCaptureSource
                            Layout.fillWidth: true
                            hostAddress: addressText.text
                            probingEnabled: addPcDialog.visible
                            onCaptureSourceChanged: {
                                addHostLayout.selectLayout(0)
                                Qt.callLater(addPcDialog.applyProfileBitrate)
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
                            id: addEncodingProfile
                            Layout.fillWidth: true
                            visible: count !== 1
                            captureSource: addCaptureSource.captureSource
                            onActivated: {
                                addPcDialog.applyProfileBitrate()
                                addPcDialog.ensureVirtualModesCompatible()
                            }
                        }
                        Rectangle {
                            visible: addEncodingProfile.count === 1
                            Layout.fillWidth: true; implicitHeight: 42
                            color: theme.field; radius: 5; border.color: theme.border
                            Label {
                                anchors.fill: parent; anchors.margins: 7
                                text: addEncodingProfile.currentText; textFormat: Text.PlainText; wrapMode: Text.Wrap
                                verticalAlignment: Text.AlignVCenter; color: theme.textPrimary; font.pixelSize: 12
                            }
                        }
                    }
                },
                Rectangle { Layout.fillWidth: true; Layout.topMargin: 8; Layout.bottomMargin: 6; height: 1; color: theme.borderSubtle },
                PlankBitrateControl {
                    id: addBitrateSlider
                    Layout.fillWidth: true
                    from: StreamingPreferences.plankBitrateMinimumKbps()
                    to: StreamingPreferences.plankBitrateMaximumKbps()
                    stepSize: StreamingPreferences.plankBitrateStepKbps()
                    onMoved: addPcDialog.rememberProfileBitrate()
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
                    id: addUsb
                    objectName: "addUsbForwarding"
                    inventoryActive: addPcDialog.visible && addPages.currentPage === 3 && addPages.showUsb
                    onInventoryRequested: updateInventory(ComputerManager.localTangentPanels(selected))
                    visible: Qt.platform.os === "linux" && addCaptureSource.captureSource !== 2
                    Layout.fillWidth: true
                }
            ]
        }
    }
}
