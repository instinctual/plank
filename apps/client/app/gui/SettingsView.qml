import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Layouts
import QtQuick.Window

import StreamingPreferences 1.0
import ComputerManager 1.0
import SystemProperties 1.0

FocusScope {
    id: settingsPage
    objectName: qsTr("Preferences")
    property int category: 0
    readonly property bool narrowNavigation: width < 720
    signal languageChanged()
    readonly property var categories: [
        [qsTr("General"), "sliders-horizontal"], [qsTr("Video"), "monitor"],
        [qsTr("Audio & camera"), "volume-2"], [qsTr("Keyboard"), "keyboard"],
        [qsTr("Network"), "network"]
    ]
    PlankTheme { id: theme }
    Loader {
        id: macPermissionsDialog
        active: Qt.platform.os === "osx"
        source: active ? "MacPermissionsDialog.qml" : ""
    }
    property bool visited: false
    StackView.onActivated: visited = true
    StackView.onDeactivating: StreamingPreferences.save()
    Component.onDestruction: if (visited) StreamingPreferences.save()

    component CategorySection: PlankSection {
        required property int categoryIndex
        property bool supported: true
        width: fields.width
        visible: supported && settingsPage.category === categoryIndex
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0
        Rectangle {
            visible: !settingsPage.narrowNavigation
            Layout.preferredWidth: 211
            Layout.fillHeight: true
            color: theme.row
            Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: theme.outline }
            ColumnLayout {
                id: navigation
                anchors.fill: parent
                anchors.margins: 11
                anchors.rightMargin: 12
                spacing: 3
                Label {
                    text: qsTr("Preferences")
                    Layout.fillWidth: true
                    Layout.topMargin: 11; Layout.leftMargin: 10; Layout.bottomMargin: 19
                    font.pixelSize: 21; font.weight: Font.Bold
                    color: theme.textPrimary
                    wrapMode: Text.Wrap
                }
                Repeater {
                    model: settingsPage.categories
                    delegate: ItemDelegate {
                        id: categoryButton
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        implicitHeight: 43
                        padding: 10
                        spacing: 10
                        font.pixelSize: 17
                        font.weight: Font.Normal
                        Material.foreground: highlighted ? theme.selectedText : theme.detail
                        Material.accent: theme.selectedText
                        text: modelData[0].replace(/&/g, "&&"); Accessible.name: modelData[0]
                        icon.source: "qrc:/res/interface/" + modelData[1] + ".svg"
                        icon.width: 20; icon.height: 20
                        icon.color: highlighted ? theme.accent : theme.detail
                        highlighted: settingsPage.category === index
                        Accessible.selected: highlighted
                        ToolTip.text: modelData[0]
                        ToolTip.visible: implicitContentWidth > availableWidth && (hovered || visualFocus)
                        onClicked: settingsPage.category = index
                        background: Rectangle {
                            color: categoryButton.highlighted ? theme.selected : categoryButton.hovered ? theme.surfaceHover : "transparent"
                            radius: theme.radiusSmall
                            border.width: categoryButton.visualFocus ? 1 : 0
                            border.color: theme.focus
                            Rectangle {
                                visible: categoryButton.highlighted
                                y: 3; width: 2; height: parent.height - 6
                                color: theme.focus
                            }
                        }
                    }
                }
                Item { Layout.fillHeight: true }
            }
        }
        ScrollView {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            padding: settingsPage.width < 760 ? 14 : 26
            topPadding: settingsPage.width < 760 ? 14 : 22
            contentWidth: availableWidth
            contentHeight: fields.implicitHeight
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            Connections {
                target: settingsPage
                function onCategoryChanged() { scroll.contentItem.contentY = 0 }
            }
            Column {
                id: fields
                width: scroll.availableWidth
                spacing: 30
                RowLayout {
                    id: categoryHeading
                    width: fields.width
                    Label {
                        text: settingsPage.narrowNavigation ? qsTr("Preferences") : settingsPage.categories[settingsPage.category][0]
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        font.pixelSize: 22; font.weight: Font.Bold
                        color: theme.textPrimary
                        wrapMode: Text.Wrap
                    }
                    PlankComboBox {
                        id: categorySelector
                        visible: settingsPage.narrowNavigation
                        Layout.preferredWidth: 196
                        Layout.maximumWidth: fields.width * 0.55
                        Accessible.name: qsTr("Preference category")
                        model: settingsPage.categories.map(function (category) { return category[0] })
                        currentIndex: settingsPage.category
                        onActivated: settingsPage.category = currentIndex
                    }
                }
                CategorySection {
                    categoryIndex: 0
                    title: qsTr("Interface")
                    symbol: "settings"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel {
                            id: languageTitle
                            text: qsTr("Language")
                        }

                        AutoResizingComboBox {
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            Layout.preferredWidth: Math.min(fields.width * 0.6, Math.max(157, desiredWidth))
                            Layout.minimumWidth: 0
                            Accessible.name: languageTitle.text
                            // ignore setting the index at first, and actually set it when the component is loaded
                            Component.onCompleted: {
                                var saved_language = StreamingPreferences.language
                                currentIndex = 0
                                for (var i = 0; i < languageListModel.count; i++) {
                                    var el_language = languageListModel.get(i).val;
                                    if (saved_language === el_language) {
                                        currentIndex = i
                                        break
                                    }
                                }

                            }

                            id: languageComboBox
                            textRole: "text"
                            model: ListModel {
                                id: languageListModel
                                ListElement {
                                    text: qsTr("Automatic")
                                    val: StreamingPreferences.LANG_AUTO
                                }
                                ListElement {
                                    text: "Deutsch" // German
                                    val: StreamingPreferences.LANG_DE
                                }
                                ListElement {
                                    text: "English"
                                    val: StreamingPreferences.LANG_EN
                                }
                                ListElement {
                                    text: "Français" // French
                                    val: StreamingPreferences.LANG_FR
                                }
                                ListElement {
                                    text: "简体中文" // Simplified Chinese
                                    val: StreamingPreferences.LANG_ZH_CN
                                }
                                ListElement {
                                    text: "Norwegian Bokmål"
                                    val: StreamingPreferences.LANG_NB_NO
                                }
                                ListElement {
                                    text: "русский" // Russian
                                    val: StreamingPreferences.LANG_RU
                                }
                                ListElement {
                                    text: "Español" // Spanish
                                    val: StreamingPreferences.LANG_ES
                                }
                                ListElement {
                                    text: "日本語" // Japanese
                                    val: StreamingPreferences.LANG_JA
                                }
                                ListElement {
                                    text: "Tiếng Việt" // Vietnamese
                                    val: StreamingPreferences.LANG_VI
                                }
                                ListElement {
                                    text: "ภาษาไทย" // Thai
                                    val: StreamingPreferences.LANG_TH
                                }
                                ListElement {
                                    text: "한국어" // Korean
                                    val: StreamingPreferences.LANG_KO
                                }
                                ListElement {
                                    text: "Magyar" // Hungarian
                                    val: StreamingPreferences.LANG_HU
                                }
                                ListElement {
                                    text: "Nederlands" // Dutch
                                    val: StreamingPreferences.LANG_NL
                                }
                                ListElement {
                                    text: "Svenska" // Swedish
                                    val: StreamingPreferences.LANG_SV
                                }
                                ListElement {
                                    text: "Türkçe" // Turkish
                                    val: StreamingPreferences.LANG_TR
                                }
                                /* ListElement {
                                    text: "Українська" // Ukrainian
                                    val: StreamingPreferences.LANG_UK
                                } */
                                ListElement {
                                    text: "繁體中文" // Traditional Chinese
                                    val: StreamingPreferences.LANG_ZH_TW
                                }
                                ListElement {
                                    text: "Português" // Portuguese
                                    val: StreamingPreferences.LANG_PT
                                }
                                /* ListElement {
                                    text: "Português do Brasil" // Brazilian Portuguese
                                    val: StreamingPreferences.LANG_PT_BR
                                } */
                                ListElement {
                                    text: "Ελληνικά" // Greek
                                    val: StreamingPreferences.LANG_EL
                                }
                                ListElement {
                                    text: "Italiano" // Italian
                                    val: StreamingPreferences.LANG_IT
                                }
                                /* ListElement {
                                    text: "हिन्दी, हिंदी" // Hindi
                                    val: StreamingPreferences.LANG_HI
                                } */
                                ListElement {
                                    text: "Język polski" // Polish
                                    val: StreamingPreferences.LANG_PL
                                }
                                ListElement {
                                    text: "Čeština" // Czech
                                    val: StreamingPreferences.LANG_CS
                                }
                                /* ListElement {
                                    text: "עִבְרִית" // Hebrew
                                    val: StreamingPreferences.LANG_HE
                                } */
                                /* ListElement {
                                    text: "کرمانجیی خواروو" // Central Kurdish
                                    val: StreamingPreferences.LANG_CKB
                                } */
                                /* ListElement {
                                    text: "Lietuvių kalba" // Lithuanian
                                    val: StreamingPreferences.LANG_LT
                                } */
                                /* ListElement {
                                    text: "Eesti" // Estonian
                                    val: StreamingPreferences.LANG_ET
                                } */
                            }
                            // ::onActivated must be used, as it only listens for when the index is changed by a human
                            onActivated : {
                                // Retranslating is expensive, so only do it if the language actually changed
                                var new_language = languageListModel.get(currentIndex).val
                                if (StreamingPreferences.language !== new_language) {
                                    StreamingPreferences.language = languageListModel.get(currentIndex).val
                                    if (!StreamingPreferences.retranslate()) {
                                        ToolTip.show(qsTr("You must restart PLANK Client for this change to take effect"), 5000)
                                    }
                                    else {
                                        // Signal other controls to adjust their text
                                        languageChanged()
                                    }
                                }
                            }
                        }

                        PlankSettingLabel {
                            text: qsTr("Keep display awake while streaming")
                        }

                        PlankCheckBox {
                            id: keepAwakeCheck
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            text: ""
                            Accessible.name: qsTr("Keep the display awake while streaming")
                            checked: StreamingPreferences.keepAwake
                            onCheckedChanged: {
                                StreamingPreferences.keepAwake = checked
                            }

                            ToolTip.delay: 1000
                            ToolTip.timeout: 5000
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Prevents the screensaver from starting or the display from going to sleep while streaming.")
                        }
                    }
                }
                CategorySection {
                    categoryIndex: 1
                    title: qsTr("Playback")
                    symbol: "play"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel {
                            id: frameRateTitle
                            text: qsTr("Frame rate")
                        }

                        AutoResizingComboBox {
                                Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                                Layout.preferredWidth: Math.min(fields.width * 0.6, Math.max(157, desiredWidth))
                                Layout.minimumWidth: 0
                                Accessible.name: frameRateTitle.text
                                property int lastIndexValue

                                function updateFrameRateForSelection() {
                                    var selectedFps = parseInt(model.get(fpsComboBox.currentIndex).video_fps)
                                    if (StreamingPreferences.fps !== selectedFps) {
                                        StreamingPreferences.fps = selectedFps
                                    }

                                    lastIndexValue = currentIndex
                                }

                                NavigableDialog {
                                    id: customFpsDialog
                                    title: qsTr("Custom frame rate")
                                    modal: true
                                    focus: true
                                    width: Math.min(420, parent.width - 32)
                                    closePolicy: Popup.CloseOnEscape
                                    standardButtons: Dialog.Ok | Dialog.Cancel
                                    readonly property bool valid: fpsField.text ? fpsField.acceptableInput :
                                                                  !!fpsField.placeholderText

                                    onOpened: {
                                        standardButton(Dialog.Ok).enabled = Qt.binding(() => customFpsDialog.valid)
                                        fpsField.forceActiveFocus()
                                    }
                                    onClosed: fpsField.clear()
                                    onRejected: fpsComboBox.currentIndex = fpsComboBox.lastIndexValue
                                    onAccepted: {
                                        const fps = fpsField.text || fpsField.placeholderText
                                        const index = fpsComboBox.currentIndex
                                        if (!valid || !fpsListModel.get(index)?.is_custom) {
                                            fpsComboBox.currentIndex = fpsComboBox.lastIndexValue
                                            return
                                        }
                                        fpsListModel.setProperty(index, "video_fps", fps)
                                        fpsListModel.setProperty(index, "text", qsTr("Custom (%1 FPS)").arg(fps))
                                        fpsComboBox.updateFrameRateForSelection()
                                        fpsComboBox.recalculateWidth()
                                    }
                                    contentItem: RowLayout {
                                        spacing: 12
                                        PlankTextField {
                                            id: fpsField
                                            Layout.fillWidth: true
                                            Accessible.name: customFpsDialog.title
                                            maximumLength: 4
                                            inputMethodHints: Qt.ImhDigitsOnly
                                            placeholderText: fpsListModel.get(fpsComboBox.currentIndex)?.video_fps ?? ""
                                            validator: IntValidator { bottom: 10; top: 9999 }
                                            Keys.onReturnPressed: if (customFpsDialog.valid) customFpsDialog.accept()
                                            Keys.onEnterPressed: if (customFpsDialog.valid) customFpsDialog.accept()
                                        }
                                        Label { text: qsTr("FPS"); color: theme.detail; font.pixelSize: 17 }
                                    }
                                }

                                function addRefreshRateOrdered(fpsListModel, refreshRate, description, custom) {
                                    var indexToAdd = 0
                                    for (var j = 0; j < fpsListModel.count; j++) {
                                        var existing_fps = parseInt(fpsListModel.get(j).video_fps);

                                        if (refreshRate === existing_fps || (custom && fpsListModel.get(j).is_custom)) {
                                            // Duplicate entry, skip
                                            indexToAdd = -1
                                            break
                                        }
                                        else if (refreshRate > existing_fps) {
                                            // Candidate entrypoint after this entry
                                            indexToAdd = j + 1
                                        }
                                    }

                                    // Insert this frame rate if it's not a duplicate
                                    if (indexToAdd >= 0) {
                                        // Custom values always go at the end of the list
                                        if (custom) {
                                            indexToAdd = fpsListModel.count
                                        }

                                        fpsListModel.insert(indexToAdd,
                                                            {
                                                                "text": description,
                                                                "video_fps": ""+refreshRate,
                                                                "is_custom": custom
                                                            })
                                    }

                                    return indexToAdd
                                }

                                function reinitialize() {
                                    // Add native refresh rate for all attached displays
                                    var done = false
                                    for (var displayIndex = 0; !done; displayIndex++) {
                                        var refreshRate = SystemProperties.getRefreshRate(displayIndex);
                                        if (refreshRate === 0) {
                                            // Exceeded max count of displays
                                            done = true
                                            break
                                        }

                                        addRefreshRateOrdered(fpsListModel, refreshRate, qsTr("%1 FPS").arg(refreshRate), false)
                                    }

                                    var saved_fps = StreamingPreferences.fps
                                    var found = false
                                    for (var i = 0; i < model.count; i++) {
                                        var el_fps = parseInt(model.get(i).video_fps);

                                        // Look for a matching frame rate
                                        if (saved_fps === el_fps) {
                                            currentIndex = i
                                            found = true
                                            break
                                        }
                                    }

                                    // If we didn't find one, add a custom frame rate for the current value
                                    if (!found) {
                                        currentIndex = addRefreshRateOrdered(model, saved_fps, qsTr("Custom (%1 FPS)").arg(saved_fps), true)
                                    }
                                    else {
                                        addRefreshRateOrdered(model, "", qsTr("Custom"), true)
                                    }

                                    recalculateWidth()

                                    lastIndexValue = currentIndex
                                }

                                // ignore setting the index at first, and actually set it when the component is loaded
                                Component.onCompleted: {
                                    reinitialize()
                                    languageChanged.connect(reinitialize)
                                }

                                model: ListModel {
                                    id: fpsListModel
                                    // Other elements may be added at runtime
                                    ListElement {
                                        text: qsTr("30 FPS")
                                        video_fps: "30"
                                        is_custom: false
                                    }
                                    ListElement {
                                        text: qsTr("60 FPS")
                                        video_fps: "60"
                                        is_custom: false
                                    }
                                }

                                id: fpsComboBox
                                textRole: "text"
                                // ::onActivated must be used, as it only listens for when the index is changed by a human
                                onActivated : {
                                    if (model.get(currentIndex).is_custom) {
                                        customFpsDialog.open()
                                    }
                                    else {
                                        updateFrameRateForSelection()
                                    }
                                }
                        }

                        PlankSettingLabel {
                            text: qsTr("V-Sync")
                        }

                        PlankCheckBox {
                            id: vsyncCheck
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            hoverEnabled: true
                            text: ""
                            Accessible.name: qsTr("V-Sync")
                            checked: StreamingPreferences.enableVsync
                            onCheckedChanged: {
                                StreamingPreferences.enableVsync = checked
                            }

                            ToolTip.delay: 1000
                            ToolTip.timeout: 5000
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Disabling V-Sync allows sub-frame rendering latency, but it can display visible tearing")
                        }
                    }
                }
                CategorySection {
                    categoryIndex: 1
                    title: qsTr("Statistics")
                    symbol: "chart-no-axes-combined"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel {
                            text: qsTr("Show performance stats while streaming")
                        }

                        PlankCheckBox {
                            id: showPerformanceOverlay
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            text: ""
                            Accessible.name: qsTr("Show performance stats while streaming")
                            checked: StreamingPreferences.showPerformanceOverlay
                            onCheckedChanged: {
                                StreamingPreferences.showPerformanceOverlay = checked
                            }

                            ToolTip.delay: 1000
                            ToolTip.timeout: 5000
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Display real-time stream performance information while streaming.") + "\n\n" +
                                          (Qt.platform.os === "osx" ? qsTr("Click FPS in the session toolbar, or press Control+Option+Shift+S.") :
                                                                      qsTr("Click FPS in the session toolbar, or press Ctrl+Alt+Shift+S."))

                        }
                    }
                }
                CategorySection {
                    categoryIndex: 2
                    title: qsTr("Playback")
                    symbol: "volume-2"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel {
                            id: resAudioTitle
                            text: qsTr("Speaker layout")
                        }

                        PlankSegmented {
                            id: audioComboBox
                            Layout.alignment: Qt.AlignRight
                            readonly property var configurations: [StreamingPreferences.AC_STEREO, StreamingPreferences.AC_51_SURROUND, StreamingPreferences.AC_71_SURROUND]
                            model: [qsTr("Stereo"), "5.1", "7.1"]
                            currentIndex: Math.max(0, configurations.indexOf(StreamingPreferences.audioConfig))
                            onActivated: index => StreamingPreferences.audioConfig = configurations[index]
                            Accessible.name: qsTr("Speaker layout")
                        }

                        PlankSettingLabel {
                            text: qsTr("Mute host PC speakers while streaming")
                        }

                        PlankCheckBox {
                            id: audioPcCheck
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            text: ""
                            Accessible.name: qsTr("Mute host PC speakers while streaming")
                            checked: !StreamingPreferences.playAudioOnHost
                            onCheckedChanged: {
                                StreamingPreferences.playAudioOnHost = !checked
                            }

                            ToolTip.delay: 1000
                            ToolTip.timeout: 5000
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("You must restart any game currently in progress for this setting to take effect")
                        }

                        PlankSettingLabel {
                            text: qsTr("Mute audio when the client is inactive")
                            visible: SystemProperties.hasDesktopEnvironment
                        }

                        PlankCheckBox {
                            id: muteOnFocusLossCheck
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            text: ""
                            Accessible.name: qsTr("Mute audio stream when the client is not the active window")
                            visible: SystemProperties.hasDesktopEnvironment
                            checked: StreamingPreferences.muteOnFocusLoss
                            onCheckedChanged: {
                                StreamingPreferences.muteOnFocusLoss = checked
                            }

                            ToolTip.delay: 1000
                            ToolTip.timeout: 5000
                            ToolTip.visible: hovered
                            ToolTip.text: qsTr("Mutes streamed audio when you Alt+Tab out of the stream or click on a different window.")
                        }
                    }
                }
                CategorySection {
                    categoryIndex: 2
                    title: qsTr("Microphone")
                    symbol: "mic"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel { text: qsTr("Enable microphone") }

                        PlankSegmented {
                            Layout.alignment: Qt.AlignRight
                            model: [qsTr("Automatic"), qsTr("Manual")]
                            currentIndex: StreamingPreferences.microphoneAutomatic ? 0 : 1
                            onActivated: index => StreamingPreferences.microphoneAutomatic = index === 0
                            Accessible.name: qsTr("Enable microphone")
                            ToolTip.visible: hovered
                            ToolTip.delay: 1000
                            ToolTip.text: qsTr("Automatic starts the OS-selected microphone on a supported host after permission is granted. Manual starts muted; use the toolbar to enable it.")
                        }

                        PlankSettingLabel { text: qsTr("Select PLANK Microphone as host input") }

                        PlankSegmented {
                            Layout.alignment: Qt.AlignRight
                            model: [qsTr("Automatic"), qsTr("Manual")]
                            currentIndex: StreamingPreferences.microphoneAutomaticInput ? 0 : 1
                            onActivated: index => StreamingPreferences.microphoneAutomaticInput = index === 0
                            Accessible.name: qsTr("Select PLANK Microphone as host input")
                            ToolTip.visible: hovered
                            ToolTip.delay: 1000
                            ToolTip.text: qsTr("Automatic temporarily selects PLANK Microphone on the host. Manual leaves the input selection to you or the application. Muting always sends silence.")
                        }
                    }
                }
                CategorySection {
                    categoryIndex: 2
                    supported: StreamingPreferences.nativeCameraSupported
                    title: qsTr("Camera")
                    symbol: "camera"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel {
                            text: qsTr("Forward camera")
                            visible: StreamingPreferences.nativeCameraSupported
                        }

                        AutoResizingComboBox {
                            id: cameraComboBox
                            visible: StreamingPreferences.nativeCameraSupported
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            Layout.preferredWidth: Math.min(fields.width * 0.65, Math.max(305, desiredWidth))
                            Layout.minimumWidth: 0
                            textRole: "name"
                            valueRole: "id"
                            model: []
                            function refreshCameras() {
                                let entries = [{id: "", name: qsTr("Automatic (first supported camera)")}]
                                let devices = StreamingPreferences.cameraDevices()
                                for (let i = 0; i < devices.length; ++i) entries.push(devices[i])
                                let selected = entries.findIndex(item => item.id === StreamingPreferences.cameraDevice)
                                if (selected < 0) {
                                    entries.push({id: StreamingPreferences.cameraDevice, name: qsTr("Selected camera (disconnected)")})
                                    selected = entries.length - 1
                                }
                                model = entries
                                currentIndex = selected
                            }
                            onVisibleChanged: if (visible) refreshCameras()
                            onPressedChanged: if (pressed) refreshCameras()
                            onActivated: StreamingPreferences.cameraDevice = currentValue
                            Accessible.name: qsTr("Forward camera")
                            ToolTip.visible: hovered
                            ToolTip.delay: 1000
                            ToolTip.text: qsTr("Camera starts off. Enable it from the session toolbar, then select PLANK Camera in the host application. Native H.264 or MJPEG cameras are supported.")
                        }
                    }
                }
                CategorySection {
                    categoryIndex: 3
                    title: qsTr("Keyboard shortcuts")
                    symbol: "keyboard"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel {
                            text: qsTr("Capture system keyboard shortcuts")
                        }

                        PlankSegmented {
                            Layout.alignment: Qt.AlignRight
                            readonly property var modes: [StreamingPreferences.CSK_OFF, StreamingPreferences.CSK_FULLSCREEN, StreamingPreferences.CSK_ALWAYS]
                            model: [qsTr("Off"), qsTr("Fullscreen"), qsTr("Always")]
                            enabled: SystemProperties.hasDesktopEnvironment
                            currentIndex: Math.max(0, modes.indexOf(StreamingPreferences.captureSysKeysMode))
                            onActivated: index => StreamingPreferences.captureSysKeysMode = modes[index]
                            Accessible.name: qsTr("Capture system keyboard shortcuts")
                        }
                    }
                }
                CategorySection {
                    categoryIndex: 3
                    supported: Qt.platform.os === "osx"
                    title: qsTr("macOS permissions")
                    symbol: "apple"
                    contentItem: PlankSettingsGrid {
                        PlankButton {
                            visible: Qt.platform.os === "osx"
                            Layout.topMargin: 16
                            Layout.columnSpan: 2
                            text: qsTr("Review permissions…")
                            enabled: macPermissionsDialog.status === Loader.Ready
                            onClicked: macPermissionsDialog.item.open()
                        }
                    }
                }
                CategorySection {
                    categoryIndex: 4
                    objectName: "transportPreferences"
                    title: qsTr("Transport")
                    symbol: "network"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel {
                            text: qsTr("Determine QUIC MTU automatically")
                            HoverHandler { id: automaticMtuHover }
                        }

                        PlankCheckBox {
                            id: automaticQuicMtuCheckBox
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            text: ""
                            Accessible.name: qsTr("Determine QUIC MTU automatically")
                            Accessible.description: mtuHelp.text
                            checked: StreamingPreferences.quicUdpPayloadMtu === 0
                            onClicked: {
                                StreamingPreferences.quicUdpPayloadMtu = checked ? 0 : quicMtuSpinBox.value
                            }
                        }

                        PlankSettingLabel {
                            id: mtuLabel
                            text: qsTr("Maximum QUIC UDP payload")
                            HoverHandler { id: mtuHover }
                            PlankSettingHelp {
                                id: mtuHelp
                                visible: automaticMtuHover.hovered || mtuHover.hovered ||
                                    automaticQuicMtuCheckBox.hovered || automaticQuicMtuCheckBox.visualFocus ||
                                    quicMtuSpinBox.hovered || quicMtuSpinBox.visualFocus
                                text: automaticQuicMtuCheckBox.checked ?
                                          qsTr("Automatic subtracts protocol headers and a 20-byte safety margin from the interface MTU, with a 1344-byte ceiling on ZeroTier routes. The size stays fixed during the connection; downstream limits are not probed.") :
                                          qsTr("The complete QUIC UDP payload, excluding IP and UDP headers. Must be at least 1200 bytes and fit the known interface MTU with headers and a 20-byte safety margin.")
                            }
                        }

                        PlankSpinBox {
                            id: quicMtuSpinBox
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            Accessible.name: mtuLabel.text
                            Accessible.description: mtuHelp.text
                            unit: qsTr("bytes")
                            from: 1200
                            to: 65527
                            stepSize: 1
                            enabled: !automaticQuicMtuCheckBox.checked
                            value: StreamingPreferences.quicUdpPayloadMtu === 0 ? 1344 :
                                       StreamingPreferences.quicUdpPayloadMtu
                            onValueModified: {
                                if (enabled) {
                                    StreamingPreferences.quicUdpPayloadMtu = value
                                }
                            }
                        }
                    }
                }
                CategorySection {
                    categoryIndex: 4
                    title: qsTr("Session recovery")
                    symbol: "refresh-cw"
                    contentItem: PlankSettingsGrid {
                        PlankSettingLabel {
                            id: timeoutLabel
                            text: qsTr("Unreachable host timeout")
                        }

                        PlankSpinBox {
                            id: unreachableTimeoutSpinBox
                            Layout.alignment: Qt.AlignRight | Qt.AlignVCenter
                            Accessible.name: timeoutLabel.text
                            unit: qsTr("seconds")
                            from: 5
                            to: 300
                            stepSize: 5
                            value: StreamingPreferences.plankUnreachableTimeoutSeconds
                            onValueModified: {
                                StreamingPreferences.plankUnreachableTimeoutSeconds = value
                            }
                        }

                        Label {
                            id: unreachableActionLabel
                            Layout.columnSpan: 2
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.topMargin: 16
                            Layout.bottomMargin: 10
                            font.pixelSize: 17
                            color: theme.textPrimary
                            wrapMode: Text.Wrap
                            text: qsTr("When the host remains unreachable")
                            HoverHandler { id: recoveryHover }
                            PlankSettingHelp {
                                id: recoveryHelp
                                visible: !unreachableActionComboBox.down && (recoveryHover.hovered ||
                                    unreachableActionComboBox.hovered || unreachableActionComboBox.visualFocus)
                                text: SystemProperties.automaticSessionRecovery ?
                                          qsTr("When keeping the session open, the timeout displays a status message without pausing reconnection. The message closes automatically when the session recovers. You can disconnect at any time.") :
                                          qsTr("The stream window and toolbar remain responsive while PLANK retries the host.")
                            }
                        }

                        AutoResizingComboBox {
                            id: unreachableActionComboBox
                            Layout.columnSpan: 2
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Accessible.name: unreachableActionLabel.text
                            Accessible.description: recoveryHelp.text
                            textRole: "text"
                            model: ListModel {
                                id: unreachableActionListModel
                                ListElement {
                                    text: qsTr("Ask whether to disconnect or keep waiting")
                                    val: StreamingPreferences.PLANK_UNREACHABLE_ASK
                                }
                                ListElement {
                                    text: qsTr("Disconnect automatically")
                                    val: StreamingPreferences.PLANK_UNREACHABLE_DISCONNECT
                                }
                            }
                            Component.onCompleted: {
                                if (SystemProperties.automaticSessionRecovery) {
                                    unreachableActionListModel.setProperty(0, "text", qsTr("Keep waiting and reconnect automatically"))
                                }
                                currentIndex = StreamingPreferences.plankUnreachableAction === StreamingPreferences.PLANK_UNREACHABLE_DISCONNECT ? 1 : 0
                            }
                            onActivated: {
                                StreamingPreferences.plankUnreachableAction = model.get(currentIndex).val
                            }
                        }
                    }
                }
            }
        }
    }
}
