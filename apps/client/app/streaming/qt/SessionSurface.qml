import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window

Item {
    id: surface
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

    Text {
        visible: sessionWindow.statusText.length > 0 && !sessionWindow.waiting
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        anchors.margins: 20
        text: sessionWindow.statusText
        color: "#f1f2f5"
        style: Text.Outline
        styleColor: "#111111"
        font.pixelSize: 20
    }

    Text {
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.margins: 12
        width: parent.width - 24
        text: sessionWindow.statisticsText
        visible: sessionWindow.statisticsVisible && !sessionWindow.waiting
        color: "#ffff90"
        font.family: "monospace"
        font.pixelSize: 16
        wrapMode: Text.Wrap
        style: Text.Outline
        styleColor: "#000000"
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

    component StatReadout: Item {
        id: stat
        required property string label
        required property string value
        required property string widthSample
        property bool information: false
        property color valueColor: "#f6f8fa"
        implicitWidth: Math.max(labelText.implicitWidth + (information ? 16 : 0), valueText.implicitWidth, Math.ceil(valueMetrics.advanceWidth))
        implicitHeight: labelText.implicitHeight + valueText.implicitHeight
        Text {
            id: labelText
            objectName: "statLabel"
            text: stat.label
            color: "#97a1ae"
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

    Rectangle {
        id: toolbar
        z: 2
        objectName: "sessionToolbar"
        visible: sessionWindow.toolbarVisible && !sessionWindow.waiting
        x: Math.round(Math.max(0, surface.width - width) * sessionWindow.toolbarPosition)
        y: 0
        width: row.implicitWidth + 16
        height: 39
        color: "#2b3038"
        radius: 5

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 8
            Item {
                objectName: "toolbarHandle"
                width: 18
                height: 32
                Text { anchors.centerIn: parent; text: "⠿"; color: "#c3c8d0"; font.pixelSize: 20 }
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
                objectName: "fpsStat"
                label: "FPS"
                value: (sessionWindow.telemetry.fps || 0).toFixed(1)
                widthSample: "999.9"
            }
            StatReadout {
                id: videoStat
                objectName: "videoStat"
                label: qsTr("Video")
                information: true
                value: (sessionWindow.telemetry.videoMbps || 0).toFixed(1) + " Mbps"
                widthSample: "999.9 Mbps"
                T.Button {
                    anchors.fill: parent
                    anchors.topMargin: -3
                    anchors.bottomMargin: -3
                    objectName: "videoDetailsButton"
                    focusPolicy: Qt.NoFocus
                    hoverEnabled: true
                    background: Rectangle { radius: 3; color: parent.hovered ? "#18ffffff" : "transparent" }
                    Accessible.name: qsTr("Video details")
                    ToolTip.text: qsTr("Video details")
                    ToolTip.visible: hovered && !videoDetailsPopup.visible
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
        y: toolbar.height + 3
        width: Math.min(382, surface.width)
        height: Math.min(detailsColumn.implicitHeight + 2 * padding, Math.max(1, surface.height - y))
        padding: 14
        popupType: Popup.Item
        focus: true
        modal: true
        dim: false
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        readonly property var details: sessionWindow.telemetry.videoDetails || ({})
        Connections {
            target: sessionWindow
            function onWaitingChanged() { if (sessionWindow.waiting) videoDetailsPopup.close() }
        }
        background: Rectangle { color: "#2b3038"; radius: 5; border.color: "#4a525e" }
        contentItem: Flickable {
            clip: true
            contentWidth: width
            contentHeight: detailsColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: detailsColumn
                width: parent.width
                spacing: 4
                Label { text: qsTr("Video details"); color: "#f6f8fa"; font.bold: true; font.pixelSize: 15 }
                Repeater {
                    model: [
                        [qsTr("Bookmark"), sessionWindow.telemetry.bookmarkCapture],
                        [qsTr("Session"), videoDetailsPopup.details.stage],
                        [qsTr("Capture"), videoDetailsPopup.details.source],
                        [qsTr("Fallback"), videoDetailsPopup.details.fallback],
                        [qsTr("Stream"), videoDetailsPopup.details.stream],
                        [qsTr("Format"), videoDetailsPopup.details.format],
                        [qsTr("Encoder"), videoDetailsPopup.details.encoder],
                        [qsTr("Target"), videoDetailsPopup.details.target],
                        [qsTr("Preset"), videoDetailsPopup.details.preset],
                        [qsTr("Pass mode"), videoDetailsPopup.details.passes],
                        [qsTr("VBV buffer"), videoDetailsPopup.details.vbv],
                        [qsTr("Lookahead"), videoDetailsPopup.details.lookahead],
                        [qsTr("B-frames"), videoDetailsPopup.details.bFrames]
                    ]
                    RowLayout {
                        required property var modelData
                        visible: !!modelData[1]
                        Layout.fillWidth: true
                        Label { text: modelData[0]; Layout.preferredWidth: 88; color: "#aeb9c6" }
                        Label {
                            text: modelData[1] || ""
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: "#f6f8fa"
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
            }
        }
    }

    Rectangle {
        objectName: "recoveryOverlay"
        z: 3
        visible: sessionWindow.waiting
        anchors.fill: parent
        color: "#55000000"
        MouseArea { anchors.fill: parent }
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(440, surface.width - 24)
            height: 160
            radius: 8
            color: "#303640"
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 18
                Text { text: "Waiting for workstation"; font.pixelSize: 19; color: "white" }
                Text { text: "Reconnecting automatically…"; font.pixelSize: 14; color: "#e1e4ea" }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    Button {
                        objectName: "recoveryDisconnectButton"
                        text: "Disconnect"
                        onClicked: sessionWindow.disconnectSession()
                    }
                }
            }
        }
    }
}
