import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window

Item {
    id: surface
    PlankTheme { id: theme }
    width: 1280
    height: 720

    // Qualification background only. The production presenter will draw under
    // this scene directly; this rectangle is not a CPU video upload path.
    Rectangle {
        visible: !sessionWindow.liveSession
        x: sessionWindow.videoRect.x
        y: sessionWindow.videoRect.y
        width: sessionWindow.videoRect.width
        height: sessionWindow.videoRect.height
        color: "#22272e"
        border.color: "#637083"
        Text {
            anchors.centerIn: parent
            text: "Qt session surface — no remote connection"
            color: "#ccd3dd"
            font.pixelSize: 16
        }
    }

    Rectangle {
        id: handoff
        visible: sessionWindow.statusText.length > 0 && !sessionWindow.waiting
        anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 18
        width: Math.min(parent.width - 36, message.implicitWidth + 28)
        height: message.implicitHeight + 20
        radius: 7; color: theme.surface; border.color: theme.border
        Text {
            id: message
            anchors.centerIn: parent
            width: parent.width - 24
            text: sessionWindow.statusText
            textFormat: Text.PlainText; wrapMode: Text.Wrap
            color: theme.textPrimary; font.pixelSize: 14; font.weight: Font.DemiBold
        }
    }

    PerformanceStatistics {
        objectName: "performanceStatistics"
        visible: sessionWindow.statisticsVisible && !sessionWindow.waiting
        z: 1
        readonly property int margin: 8
        property point draggedPosition: Qt.point(-1, -1)
        readonly property real defaultX: toolbar.x + row.x + fpsStat.x + (fpsStat.width - width) / 2
        readonly property real defaultY: toolbar.y + toolbar.height + margin
        function fit(value, extent, panelExtent, reserved) {
            const gap = Math.min(margin, Math.max(0, (extent - panelExtent) / 2))
            return Math.round(Math.min(extent - panelExtent - gap, Math.max(gap + reserved, value)))
        }
        width: Math.min(implicitWidth, Math.max(1, surface.width - 2 * margin))
        height: Math.min(implicitHeight, Math.max(1, surface.height - sessionWindow.toolbarTop - 2 * margin))
        x: fit(draggedPosition.x < 0 ? defaultX : draggedPosition.x, surface.width, width, 0)
        y: fit(draggedPosition.y < 0 ? defaultY : draggedPosition.y, surface.height, height, sessionWindow.toolbarTop)
        onMoveRequested: (left, top) => {
            draggedPosition = Qt.point(fit(left, surface.width, width, 0), fit(top, surface.height, height, sessionWindow.toolbarTop))
        }
        snapshot: sessionWindow.statistics
        details: sessionWindow.videoDetails
        bookmark: sessionWindow.bookmarkCapture
        onDismiss: sessionWindow.toggleStatistics()
    }

    // Own the compact control's geometry instead of inheriting Material's
    // text-button padding/insets, which can squeeze the icon to a few pixels.
    // Qt's button template still owns activation, hover and accessibility.
    component ToolButton: T.Button {
        id: control
        property url iconSource
        property string iconName
        implicitWidth: 32
        implicitHeight: 32
        focusPolicy: Qt.NoFocus
        hoverEnabled: true
        padding: 4
        Accessible.name: ToolTip.text
        background: Rectangle {
            radius: 4
            color: control.down ? "#525862" : control.hovered ? "#444a53" : "transparent"
        }
        contentItem: ToolbarIcon {
            objectName: control.iconName
            source: control.iconSource
        }
        ToolTip.visible: hovered
    }

    // Fixed vector resources avoid font substitutions and Canvas repaint state
    // when the toolbar is hidden, shown or moved between display scales.
    component ToolbarIcon: Item {
        implicitWidth: 24
        implicitHeight: 24
        property alias source: iconImage.source
        readonly property int status: iconImage.status
        Image {
            id: iconImage
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            sourceSize.width: Math.round(width * Screen.devicePixelRatio)
            sourceSize.height: Math.round(height * Screen.devicePixelRatio)
        }
    }

    component Divider: Rectangle {
        x: -5; anchors.verticalCenter: parent.verticalCenter
        width: 1; height: 20; color: theme.borderSubtle
    }
    component StatReadout: Item {
        id: stat
        required property string label
        required property string value
        required property string widthSample
        property bool information: false
        property color valueColor: theme.textPrimary
        implicitWidth: Math.max(labelText.implicitWidth + (information ? 16 : 0), valueText.implicitWidth, Math.ceil(valueMetrics.advanceWidth))
        implicitHeight: labelText.implicitHeight + valueText.implicitHeight
        Text {
            id: labelText
            objectName: "statLabel"
            text: stat.label
            color: theme.textSecondary
            font.pixelSize: 11
        }
        Text {
            id: valueText
            objectName: "statValue"
            y: labelText.height
            text: stat.value
            color: stat.valueColor
            font.pixelSize: 13
        }
        ToolbarIcon {
            visible: stat.information
            width: 13; height: 13
            x: labelText.implicitWidth + 3
            anchors.verticalCenter: labelText.verticalCenter
            source: "icons/info.svg"
        }
        TextMetrics {
            id: valueMetrics
            font: valueText.font
            text: stat.widthSample
        }
    }

    component ReadoutButton: T.Button {
        required property bool panelVisible
        anchors.fill: parent
        anchors.topMargin: -3; anchors.bottomMargin: -3
        focusPolicy: Qt.NoFocus
        hoverEnabled: true
        background: Rectangle { radius: 3; color: parent.hovered ? "#18ffffff" : "transparent" }
        Accessible.name: text
        ToolTip.text: text
        ToolTip.visible: hovered && !panelVisible
    }

    Rectangle {
        id: toolbar
        z: 2
        objectName: "sessionToolbar"
        visible: sessionWindow.toolbarVisible && !sessionWindow.waiting
        x: Math.round(Math.max(0, surface.width - width) * sessionWindow.toolbarPosition)
        y: sessionWindow.toolbarTop
        width: row.implicitWidth + 16
        height: 39
        color: theme.surface
        border.color: theme.border
        radius: 6

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 8
            Item {
                objectName: "toolbarHandle"
                width: 18
                height: 32
                Grid {
                    anchors.centerIn: parent; columns: 2; spacing: 2
                    Repeater { model: 8; Rectangle { width: 2; height: 2; radius: 1; color: theme.textSecondary } }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    property real grabOffset: 0
                    onPressed: mouse => {
                        grabOffset = mapToItem(surface, mouse.x, mouse.y).x - toolbar.x
                    }
                    onPositionChanged: mouse => {
                        if (pressed)
                            sessionWindow.moveToolbar(mapToItem(surface, mouse.x, mouse.y).x - grabOffset)
                    }
                }
            }
            ToolButton {
                objectName: "pinButton"
                iconName: "pinIcon"
                iconSource: sessionWindow.pinned ? "icons/pin.svg" : "icons/pin-off.svg"
                ToolTip.text: sessionWindow.pinned ? "Unpin toolbar" : "Pin toolbar"
                onClicked: sessionWindow.pinned = !sessionWindow.pinned
            }
            StatReadout {
                id: fpsStat
                objectName: "fpsStat"
                Divider {}
                label: "FPS"
                information: true
                value: (sessionWindow.telemetry.fps || 0).toFixed(1)
                widthSample: "999.9"
                ReadoutButton {
                    objectName: "fpsStatisticsButton"
                    text: qsTr("Performance statistics")
                    panelVisible: sessionWindow.statisticsVisible
                    onClicked: sessionWindow.toggleStatistics()
                }
            }
            StatReadout {
                id: videoStat
                objectName: "videoStat"
                label: qsTr("Video")
                information: true
                value: (sessionWindow.telemetry.videoMbps || 0).toFixed(1) + " Mbps"
                widthSample: "999.9 Mbps"
                ReadoutButton {
                    objectName: "videoDetailsButton"
                    text: qsTr("Video details")
                    panelVisible: videoDetailsPopup.visible
                    onClicked: videoDetailsPopup.open()
                }
            }
            StatReadout {
                objectName: "lossStat"
                property real loss: sessionWindow.telemetry.loss === undefined ? -1 : sessionWindow.telemetry.loss
                label: "Loss"
                value: (loss < 0 ? "—" : loss.toFixed(3)) + "%"
                widthSample: "100.000%"
                valueColor: {
                    if (loss < 0) return "#8aa6c9"
                    const blue = [52, 132, 228], green = [52, 199, 110], red = [239, 88, 88]
                    const a = loss <= 5 ? blue : green, b = loss <= 5 ? green : red
                    const t = Math.min(1, Math.max(0, loss <= 5 ? loss / 5 : (loss - 5) / 5))
                    return Qt.rgba((a[0] + (b[0] - a[0]) * t) / 255, (a[1] + (b[1] - a[1]) * t) / 255,
                                   (a[2] + (b[2] - a[2]) * t) / 255, 1)
                }
            }
            StatReadout {
                objectName: "rttStat"
                readonly property real milliseconds: Number(sessionWindow.telemetry.rtt || 0)
                label: "RTT"
                value: (milliseconds > 0 && isFinite(milliseconds) ?
                            (milliseconds > 999 ? ">999" : Math.round(milliseconds).toString()) : "—") + " ms"
                widthSample: ">999 ms"
            }
            ColumnLayout {
                spacing: 0
                TextMetrics {
                    id: targetWidthMetrics
                    font: targetText.font
                    text: "Encoder Target " + (sessionWindow.maximumBitrateKbps / 1000).toFixed(1) + " Mbps"
                }
                Text {
                    id: targetText
                    Divider { anchors.verticalCenterOffset: 6 }
                    Layout.preferredWidth: Math.max(implicitWidth, Math.ceil(targetWidthMetrics.advanceWidth))
                    text: "Encoder Target " + (sessionWindow.bitrateKbps / 1000).toFixed(1) + " Mbps"
                    color: sessionWindow.liveSession && !sessionWindow.telemetry.bitrateConfirmed ? "#edc76b" : "#eff1f4"
                    font.pixelSize: 13
                }
                Slider {
                    objectName: "bitrateSlider"
                    Layout.fillWidth: true
                    Layout.preferredWidth: Math.ceil(targetWidthMetrics.advanceWidth)
                    Layout.preferredHeight: 16
                    from: sessionWindow.minimumBitrateKbps
                    to: sessionWindow.maximumBitrateKbps
                    stepSize: sessionWindow.bitrateStepKbps
                    value: sessionWindow.bitrateKbps
                    focusPolicy: Qt.NoFocus
                    enabled: !sessionWindow.liveSession || !!sessionWindow.telemetry.bitrateEnabled
                    onMoved: sessionWindow.bitrateKbps = Math.round(value)
                }
            }
            RowLayout {
                objectName: "toolbarControls"
                spacing: 4
                ToolButton {
                    objectName: "microphoneButton"
                    iconName: "microphoneIcon"
                    visible: !!sessionWindow.telemetry.microphoneSupported
                    // Green only after the Host acknowledges capture.
                    iconSource: sessionWindow.telemetry.microphoneState === 2 ? "icons/microphone-active.svg" : "icons/microphone.svg"
                    ToolTip.text: ["Microphone off", "Starting microphone", "Microphone on", "Microphone unavailable"][sessionWindow.telemetry.microphoneState || 0]
                    onClicked: sessionWindow.toggleMicrophone()
                }
                ToolButton {
                    objectName: "cameraButton"
                    iconName: "cameraIcon"
                    visible: !!sessionWindow.telemetry.cameraSupported
                    iconSource: sessionWindow.telemetry.cameraState === 2 ? "icons/camera-active.svg" : "icons/camera.svg"
                    ToolTip.text: ["Camera off", "Starting camera", "Camera on", "Camera unavailable"][sessionWindow.telemetry.cameraState || 0]
                    onClicked: sessionWindow.toggleCamera()
                }
                ToolButton {
                    objectName: "fullscreenButton"
                    iconName: "fullscreenIcon"
                    iconSource: sessionWindow.fullscreen ? "icons/fullscreen-exit.svg" : "icons/fullscreen-enter.svg"
                    ToolTip.text: sessionWindow.fullscreen ? "Restore window" : "Enter fullscreen"
                    onClicked: sessionWindow.toggleFullscreen()
                }
                ToolButton {
                    id: displayMenuButton
                    objectName: "displayMenuButton"
                    iconName: "displayMenuIcon"
                    iconSource: "icons/display-menu.svg"
                    implicitWidth: 20
                    visible: sessionWindow.canSpanDisplays
                    ToolTip.text: "Fullscreen displays"
                    onClicked: displayMenu.open()
                    Menu {
                        id: displayMenu
                        objectName: "displayMenu"
                        y: displayMenuButton.height
                        width: Math.max(singleDisplayItem.implicitWidth, spanDisplayItem.implicitWidth) + leftPadding + rightPadding
                        popupType: Popup.Item

                        MenuItem {
                            id: singleDisplayItem
                            objectName: "fullscreenThisMonitor"
                            text: qsTr("Fullscreen on this monitor")
                            checkable: true
                            checked: sessionWindow.fullscreen && !sessionWindow.spanningDisplays
                            onTriggered: Qt.callLater(function() { sessionWindow.fullscreenDisplays(false) })
                        }
                        MenuItem {
                            id: spanDisplayItem
                            objectName: "fullscreenBothMonitors"
                            text: qsTr("Span both monitors")
                            checkable: true
                            checked: sessionWindow.fullscreen && sessionWindow.spanningDisplays
                            onTriggered: Qt.callLater(function() { sessionWindow.fullscreenDisplays(true) })
                        }
                    }
                }
                ToolButton {
                    objectName: "minimizeButton"
                    iconName: "minimizeIcon"
                    iconSource: "icons/minimize.svg"
                    ToolTip.text: "Minimize"
                    onClicked: sessionWindow.minimize()
                }
                ToolButton {
                    objectName: "disconnectButton"
                    iconName: "disconnectIcon"
                    iconSource: "icons/close.svg"
                    ToolTip.text: "Disconnect"
                    onClicked: sessionWindow.disconnectSession()
                }
            }
        }
    }

    Binding {
        target: sessionWindow
        property: "toolbarPopupOpen"
        value: displayMenu.visible || videoDetailsPopup.visible
    }

    Popup {
        id: videoDetailsPopup
        objectName: "videoDetailsPopup"
        parent: surface
        x: Math.max(0, Math.min(toolbar.x + row.x + videoStat.x, surface.width - width))
        y: toolbar.y + toolbar.height + 3
        width: Math.min(382, surface.width)
        height: Math.min(detailsColumn.implicitHeight + 2 * padding, Math.max(1, surface.height - y))
        padding: 14
        popupType: Popup.Item
        focus: true
        modal: true
        dim: false
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        readonly property var details: sessionWindow.videoDetails
        Connections {
            target: sessionWindow
            function onWaitingChanged() { if (sessionWindow.waiting) videoDetailsPopup.close() }
        }
        background: Rectangle { color: theme.surface; radius: 5; border.color: theme.border }
        contentItem: Flickable {
            clip: true
            contentWidth: width
            contentHeight: detailsColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: detailsColumn
                width: parent.width
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    Label { text: qsTr("Video details"); Layout.fillWidth: true; color: theme.textPrimary; font.weight: Font.DemiBold; font.pixelSize: 16 }
                    ToolButton {
                        iconName: "closeVideoDetailsIcon"; iconSource: "icons/close.svg"; implicitWidth: 24; implicitHeight: 24
                        ToolTip.text: qsTr("Close video details"); onClicked: videoDetailsPopup.close()
                    }
                }
                Repeater {
                    model: [
                        [qsTr("Capture"), [[qsTr("Bookmark"), sessionWindow.bookmarkCapture], [qsTr("Active source"), videoDetailsPopup.details.source],
                                          [qsTr("Session"), videoDetailsPopup.details.stage], [qsTr("Fallback"), videoDetailsPopup.details.fallback]]],
                        [qsTr("Stream"), [[qsTr("Dimensions"), videoDetailsPopup.details.stream], [qsTr("Format"), videoDetailsPopup.details.format]]],
                        [qsTr("Encoder"), [[qsTr("Hardware"), videoDetailsPopup.details.encoder], [qsTr("Applied target"), videoDetailsPopup.details.target],
                                          [qsTr("Preset"), videoDetailsPopup.details.preset], [qsTr("Pass mode"), videoDetailsPopup.details.passes],
                                          [qsTr("VBV buffer"), videoDetailsPopup.details.vbv], [qsTr("Lookahead"), videoDetailsPopup.details.lookahead],
                                          [qsTr("B-frames"), videoDetailsPopup.details.bFrames]]]
                    ]
                    ColumnLayout {
                        id: detailGroup
                        required property var modelData
                        readonly property var fields: modelData[1].filter(field => field[1] !== undefined && field[1] !== null && String(field[1]) !== "")
                        visible: fields.length > 0
                        Layout.fillWidth: true
                        spacing: 3
                        Rectangle { Layout.fillWidth: true; height: 1; color: theme.borderSubtle }
                        Label { text: detailGroup.modelData[0]; color: theme.accent; font.pixelSize: 12; font.weight: Font.DemiBold }
                        Repeater {
                            model: detailGroup.fields
                            RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                Label { text: modelData[0]; Layout.preferredWidth: 93; color: theme.textSecondary; font.pixelSize: 12 }
                                Label { text: String(modelData[1]); Layout.fillWidth: true; textFormat: Text.PlainText; wrapMode: Text.Wrap; color: theme.textPrimary; font.pixelSize: 12 }
                            }
                        }
                    }
                }
                Label {
                    objectName: "videoDetailsUnavailable"
                    visible: !videoDetailsPopup.details.source
                    text: qsTr("The Host has not reported live video details.")
                    color: "#bec9d5"
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: theme.borderSubtle }
                T.Button {
                    id: statsAction
                    objectName: "performanceStatisticsButton"
                    Layout.fillWidth: true
                    implicitHeight: 34
                    text: sessionWindow.statisticsVisible ? qsTr("Hide performance statistics") : qsTr("Show performance statistics")
                    Accessible.name: text
                    contentItem: RowLayout {
                        Label { text: statsAction.text; Layout.fillWidth: true; color: theme.textPrimary; font.pixelSize: 13 }
                        Label { text: Qt.platform.os === "osx" ? "⌃⌥⇧S" : "Ctrl+Alt+Shift+S"; color: theme.textSecondary; font.pixelSize: 11 }
                    }
                    background: Rectangle { radius: 4; color: statsAction.hovered || statsAction.visualFocus ? theme.surfaceHover : "transparent" }
                    onClicked: { videoDetailsPopup.close(); sessionWindow.toggleStatistics() }
                }
            }
        }
    }

    Rectangle {
        objectName: "recoveryOverlay"
        z: 3
        visible: sessionWindow.waiting
        anchors.fill: parent
        color: "transparent"
        MouseArea { anchors.fill: parent }
        Rectangle {
            anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 18
            width: Math.min(surface.width - 36, recoveryRow.implicitWidth + 28)
            height: recoveryRow.implicitHeight + 20
            radius: 8; color: theme.surface; border.color: theme.border
            RowLayout {
                id: recoveryRow
                anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 2
                    Label { text: qsTr("Waiting for workstation"); font.pixelSize: 14; font.weight: Font.DemiBold; color: theme.textPrimary }
                    Label { text: qsTr("Reconnecting automatically…"); font.pixelSize: 12; color: theme.textSecondary }
                }
                Button {
                    objectName: "recoveryDisconnectButton"
                    text: qsTr("Disconnect")
                    onClicked: sessionWindow.disconnectSession()
                }
            }
        }
    }
}
