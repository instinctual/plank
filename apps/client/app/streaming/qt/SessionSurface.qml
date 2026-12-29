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
        color: theme.inset
        border.color: theme.outline
        Text {
            anchors.centerIn: parent
            text: "Qt session surface — no remote connection"
            color: theme.detail
            font.pixelSize: 16
        }
    }

    component StatusDot: Rectangle {
        implicitWidth: 9
        implicitHeight: 9
        radius: width / 2
        color: theme.accent
    }

    Rectangle {
        id: handoff
        visible: sessionWindow.statusText.length > 0 && !sessionWindow.waiting
        anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.margins: 18
        width: Math.min(parent.width - 36, message.implicitWidth + 56)
        height: message.implicitHeight + 30
        radius: theme.radiusMedium; color: theme.chrome; border.color: theme.outline
        StatusDot { x: 18; anchors.verticalCenter: parent.verticalCenter }
        Text {
            id: message
            x: 38; anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 56
            text: sessionWindow.statusText
            textFormat: Text.PlainText; wrapMode: Text.Wrap
            color: theme.textPrimary; font.pixelSize: 16
        }
    }

    PerformanceStatistics {
        objectName: "performanceStatistics"
        visible: sessionWindow.statisticsVisible && !sessionWindow.waiting
        readonly property bool detached: draggedPosition.x >= 0
        z: detached ? toolbar.z + 1 : 1
        readonly property int margin: toolbar.panelMargin
        property point draggedPosition: Qt.point(-1, -1)
        readonly property real defaultX: toolbar.vertical ? toolbar.nextTo(width) :
            toolbar.along(fpsStat.x + fpsStat.width / 2) - width / 2
        readonly property real topLimit: detached || toolbar.vertical ? sessionWindow.toolbarTop : toolbar.y + toolbar.height
        function fit(value, extent, panelExtent, reserved) {
            const gap = Math.min(margin, Math.max(0, (extent - panelExtent) / 2))
            return Math.round(Math.min(extent - panelExtent - gap, Math.max(gap + reserved, value)))
        }
        width: Math.min(implicitWidth, toolbar.vertical && !detached ? toolbar.sidePanelWidth :
                        Math.max(1, surface.width - 2 * margin))
        height: Math.min(implicitHeight, Math.max(1, surface.height - topLimit - 2 * margin))
        x: fit(detached ? draggedPosition.x : defaultX, surface.width, width, 0)
        y: fit(detached ? draggedPosition.y : toolbar.vertical ? toolbar.along(fpsStat.x + fpsStat.width / 2) : topLimit + margin,
               surface.height, height, topLimit)
        onMoveRequested: (left, top) => {
            draggedPosition = Qt.point(fit(left, surface.width, width, 0), fit(top, surface.height, height, sessionWindow.toolbarTop))
        }
        snapshot: sessionWindow.statistics
        details: sessionWindow.videoDetails
        bookmark: sessionWindow.bookmarkCapture
        onDismiss: sessionWindow.toggleStatistics()
    }

    // Keep one tooltip for the whole surface. Its owner may change while the
    // pointer moves across the toolbar or the toolbar changes dock.
    ToolTip {
        id: hoverTip
        objectName: "sessionToolTip"
        property Item owner
        parent: owner || surface
        visible: !!owner && owner.showHint
        text: owner ? owner.hint : ""
        contentItem: Text { text: hoverTip.text; wrapMode: Text.Wrap; font.pixelSize: 15; color: theme.textPrimary }
        background: Rectangle { color: theme.chrome; border.color: theme.outline; radius: theme.radiusSmall }
    }
    component HintButton: T.Button {
        id: button
        property string hint: text
        property bool showHint: visible && hovered
        focusPolicy: Qt.NoFocus
        hoverEnabled: true
        Accessible.name: hint
        onShowHintChanged: if (showHint) hoverTip.owner = button
    }

    // Own the compact control's geometry instead of inheriting Material's
    // text-button padding/insets, which can squeeze the icon to a few pixels.
    // Qt's button template still owns activation, hover and accessibility.
    component ToolButton: HintButton {
        id: control
        property url iconSource
        property string iconName
        property int iconRotation: -toolbar.angle
        implicitWidth: 32
        implicitHeight: 32
        padding: 4
        background: Rectangle {
            radius: theme.radiusSmall
            color: control.down ? theme.surfacePressed : control.hovered ? theme.surfaceHover : "transparent"
        }
        contentItem: ToolbarIcon {
            objectName: control.iconName
            rotation: control.iconRotation
            source: control.iconSource
        }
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
        width: 1; height: 24; color: theme.outline
    }
    component StatReadout: Item {
        id: stat
        required property string label
        required property string value
        required property string widthSample
        property string unit: ""
        property bool information: false
        property bool selected: false
        property color indicatorColor: "transparent"
        readonly property bool separateUnit: toolbar.vertical && unit.length > 0
        implicitWidth: toolbar.vertical ? reading.implicitHeight :
            Math.max(reading.headingWidth, valueText.implicitWidth, Math.ceil(valueMetrics.advanceWidth))
        implicitHeight: toolbar.vertical ? toolbar.thickness : reading.implicitHeight
        Item {
            id: reading
            z: 1
            anchors.centerIn: parent
            rotation: -toolbar.angle
            width: toolbar.vertical ? stat.height : stat.width
            height: toolbar.vertical ? stat.width : stat.height
            readonly property bool showInfoIcon: stat.information && !toolbar.vertical
            readonly property real headingWidth: labelText.implicitWidth + (showInfoIcon ? info.width + 3 : 0)
            readonly property real headingHeight: stat.label.length ? labelText.implicitHeight : 0
            implicitHeight: headingHeight + valueText.implicitHeight + (stat.separateUnit ? unitText.implicitHeight : 0)
            function leading(lineWidth) {
                return toolbar.vertical ? Math.round((width - lineWidth) / 2) : 0
            }
            Text {
                id: labelText
                objectName: "statLabel"
                x: reading.leading(reading.headingWidth)
                text: stat.label
                color: stat.selected ? theme.accent : theme.detail
                font.pixelSize: 11
                font.underline: stat.information && toolbar.vertical
            }
            ToolbarIcon {
                id: info
                visible: reading.showInfoIcon
                width: 13; height: 13
                x: labelText.x + labelText.implicitWidth + 3
                anchors.verticalCenter: labelText.verticalCenter
                source: "icons/info.svg"
            }
            // Keep the indicator out of the measured text width. On a side
            // dock there is room between readings, but none next to Loss %.
            Rectangle {
                objectName: "statIndicator"
                visible: stat.indicatorColor.a > 0
                color: stat.indicatorColor
                width: toolbar.vertical ? 14 : 6
                height: toolbar.vertical ? 2 : 6
                radius: height / 2
                x: toolbar.vertical ? (reading.width - width) / 2 : labelText.width + 5
                y: toolbar.vertical ? reading.height + 3 : Math.round((reading.headingHeight - height) / 2)
            }
            Text {
                id: valueText
                objectName: "statValue"
                x: reading.leading(implicitWidth)
                y: reading.headingHeight
                text: stat.value + (stat.unit && !stat.separateUnit ? " " + stat.unit : "")
                textFormat: Text.PlainText
                color: theme.textPrimary
                font.pixelSize: 13
                font.weight: toolbar.vertical ? Font.Normal : Font.DemiBold
                font.features: ({ "tnum": 1 })
            }
            Text {
                id: unitText
                objectName: "statUnit"
                x: reading.leading(implicitWidth)
                y: valueText.y + valueText.implicitHeight
                visible: stat.separateUnit
                text: stat.unit
                color: theme.detail
                font.pixelSize: 11
            }
        }
        TextMetrics {
            id: valueMetrics
            font: valueText.font
            text: stat.widthSample
        }
    }

    component ReadoutButton: HintButton {
        id: readoutButton
        readonly property bool panelVisible: parent.selected
        anchors.fill: parent
        anchors.topMargin: toolbar.vertical ? 0 : -3
        anchors.bottomMargin: anchors.topMargin
        showHint: visible && hovered && !panelVisible
        background: Rectangle {
            radius: theme.radiusSmall
            color: readoutButton.panelVisible ? theme.selected :
                   readoutButton.down ? theme.surfacePressed : readoutButton.hovered ? theme.surfaceHover : "transparent"
            Rectangle {
                visible: readoutButton.panelVisible
                y: sessionWindow.toolbarDock === Qt.LeftEdge ? 0 : parent.height - height
                width: parent.width; height: 2; color: theme.focus
            }
        }
    }

    component DisplayOption: MenuItem {
        id: option
        checkable: true
        leftPadding: 42; rightPadding: 18
        implicitWidth: implicitContentWidth + leftPadding + rightPadding
        implicitHeight: Math.max(44, implicitContentHeight + 12)
        contentItem: Text {
            text: option.text
            color: theme.textPrimary; font.pixelSize: 16
            verticalAlignment: Text.AlignVCenter
        }
        indicator: Text {
            visible: option.checked; text: "✓"
            x: 12; anchors.verticalCenter: parent.verticalCenter
            color: theme.accent; font.pixelSize: 18
        }
        background: Rectangle {
            radius: theme.radiusSmall
            color: option.down ? theme.surfacePressed : option.checked ? theme.selected :
                   option.highlighted ? theme.surfaceHover : "transparent"
            border.color: option.visualFocus ? theme.focus : "transparent"
        }
    }

    Rectangle {
        objectName: "toolbarDockPreview"
        readonly property int edge: handleArea.targetEdge
        visible: handleArea.dragging && edge !== 0 && edge !== sessionWindow.toolbarDock
        readonly property bool side: edge !== Qt.TopEdge
        z: 1
        width: Math.min(surface.width, side ? toolbar.thickness : row.implicitWidth + 16)
        height: Math.min(surface.height - sessionWindow.toolbarTop, side ? row.implicitWidth + 16 : toolbar.thickness)
        x: side ? (edge === Qt.LeftEdge ? 0 : surface.width - width) : (surface.width - width) / 2
        y: side ? toolbar.sideY(height, handleArea.dropPosition(edge)) : sessionWindow.toolbarTop
        radius: theme.radiusSmall; color: Qt.alpha(theme.selected, 0.5); border.width: 2; border.color: theme.focus
    }

    Rectangle {
        id: toolbar
        z: 2
        objectName: "sessionToolbar"
        visible: sessionWindow.toolbarVisible && !sessionWindow.waiting
        readonly property bool vertical: sessionWindow.toolbarDock !== Qt.TopEdge
        readonly property real positionAlongEdge: handleArea.dragging ? handleArea.dragFraction : sessionWindow.toolbarPosition
        readonly property int thickness: 39
        readonly property int angle: vertical ? 90 : 0
        readonly property int panelMargin: 8
        readonly property real sidePanelWidth: Math.max(1, surface.width - width - 2 * panelMargin)
        function along(rowPosition) {
            return (vertical ? y : x) + 8 + rowPosition - toolScroll.contentX
        }
        function nextTo(popupWidth) {
            return sessionWindow.toolbarDock === Qt.LeftEdge ? x + width + panelMargin : x - popupWidth - panelMargin
        }
        function sideY(length, fraction) {
            return sessionWindow.toolbarTop + Math.round(Math.max(0, surface.height - sessionWindow.toolbarTop - length) * fraction)
        }
        x: vertical ? (sessionWindow.toolbarDock === Qt.LeftEdge ? 0 : surface.width - width) :
            Math.round(Math.max(0, surface.width - width) * positionAlongEdge)
        y: vertical ? sideY(height, positionAlongEdge) : sessionWindow.toolbarTop
        width: Math.max(1, Math.min(surface.width, vertical ? thickness : row.implicitWidth + 16))
        height: vertical ? Math.max(1, Math.min(surface.height - sessionWindow.toolbarTop, row.implicitWidth + 16)) : thickness
        color: theme.chrome
        border.color: theme.outline
        radius: theme.radiusSmall

        Flickable {
            id: toolScroll
            objectName: "toolbarViewport"
            anchors.centerIn: parent
            width: Math.max(1, (toolbar.vertical ? toolbar.height : toolbar.width) - 16)
            height: Math.min(toolbar.thickness, toolbar.vertical ? toolbar.width : toolbar.height)
            rotation: toolbar.angle
            contentWidth: row.implicitWidth
            contentHeight: height
            interactive: contentWidth > width + 1
            clip: interactive
            boundsBehavior: Flickable.StopAtBounds
            WheelHandler {
                enabled: toolbar.vertical && toolScroll.interactive
                target: null
                onWheel: event => {
                    const delta = event.pixelDelta.y || event.angleDelta.y / 3
                    toolScroll.contentX = Math.max(0, Math.min(toolScroll.contentWidth - toolScroll.width,
                                                              toolScroll.contentX - delta))
                    event.accepted = true
                }
            }
            RowLayout {
                id: row
                y: (toolScroll.height - height) / 2
                spacing: 8
                Item {
                    objectName: "toolbarHandle"
                    width: 18
                    height: 32
                    Grid {
                        anchors.centerIn: parent; columns: 2; spacing: 2
                        Repeater { model: 8; Rectangle { width: 2; height: 2; radius: 1; color: theme.soft } }
                    }
                    MouseArea {
                        id: handleArea
                        anchors.fill: parent
                        preventStealing: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        property point start
                        property real grabOffset: 0
                        property real dragFraction: 0.5
                        property bool dragging: false
                        property int targetEdge: 0
                        function edgeAt(p) {
                            // The whole handle can reach the upper corner of its own side.
                            if (sessionWindow.toolbarDock === Qt.LeftEdge && p.x <= toolbar.thickness) return Qt.LeftEdge
                            if (sessionWindow.toolbarDock === Qt.RightEdge && p.x >= surface.width - toolbar.thickness) return Qt.RightEdge
                            if (p.x <= 28) return Qt.LeftEdge
                            if (p.x >= surface.width - 28) return Qt.RightEdge
                            if (p.y <= sessionWindow.toolbarTop + 38) return Qt.TopEdge
                            return 0
                        }
                        function track(p) {
                            targetEdge = edgeAt(p)
                            if (targetEdge && targetEdge !== sessionWindow.toolbarDock) return
                            const side = toolbar.vertical
                            const travel = side ? surface.height - sessionWindow.toolbarTop - toolbar.height : surface.width - toolbar.width
                            const start = (side ? p.y - sessionWindow.toolbarTop : p.x) - grabOffset
                            if (travel > 0) dragFraction = Math.max(0, Math.min(1, start / travel))
                        }
                        function dropPosition(edge) {
                            // Changing orientation starts centered. Crossing between the two sides keeps the height.
                            return edge === sessionWindow.toolbarDock || (toolbar.vertical && edge !== Qt.TopEdge) ? dragFraction : 0.5
                        }
                        onPressed: mouse => {
                            start = mapToItem(surface, mouse.x, mouse.y)
                            grabOffset = toolbar.vertical ? start.y - toolbar.y : start.x - toolbar.x
                            dragFraction = sessionWindow.toolbarPosition
                            dragging = false
                            targetEdge = 0
                        }
                        onPositionChanged: mouse => {
                            if (!pressed) return
                            const p = mapToItem(surface, mouse.x, mouse.y)
                            if (!dragging && Math.hypot(p.x - start.x, p.y - start.y) < Qt.styleHints.startDragDistance) return
                            dragging = true
                            track(p)
                        }
                        onReleased: mouse => {
                            if (dragging) {
                                track(mapToItem(surface, mouse.x, mouse.y))
                                const edge = targetEdge || sessionWindow.toolbarDock
                                sessionWindow.dockToolbar(edge, dropPosition(edge))
                            }
                            dragging = false
                            targetEdge = 0
                        }
                        onCanceled: { dragging = false; targetEdge = 0 }
                    }
                }
                ToolButton {
                    objectName: "pinButton"
                    iconName: "pinIcon"
                    iconSource: sessionWindow.pinned ? "icons/pin.svg" : "icons/pin-off.svg"
                    hint: sessionWindow.pinned ? "Unpin toolbar" : "Pin toolbar"
                    onClicked: sessionWindow.pinned = !sessionWindow.pinned
                }
                StatReadout {
                    id: fpsStat
                    objectName: "fpsStat"
                    Divider {}
                    label: "FPS"
                    information: true
                    selected: sessionWindow.statisticsVisible
                    value: (sessionWindow.telemetry.fps || 0).toFixed(1)
                    widthSample: "999.9"
                    ReadoutButton {
                        objectName: "fpsStatisticsButton"
                        text: qsTr("Performance statistics")
                        onClicked: sessionWindow.toggleStatistics()
                    }
                }
                StatReadout {
                    id: videoStat
                    objectName: "videoStat"
                    label: qsTr("Video")
                    information: true
                    selected: videoDetailsPopup.visible
                    value: (sessionWindow.telemetry.videoMbps || 0).toFixed(1)
                    unit: "Mbps"
                    widthSample: "999.9 Mbps"
                    ReadoutButton {
                        objectName: "videoDetailsButton"
                        text: qsTr("Video details")
                        onClicked: videoDetailsPopup.open()
                    }
                }
                StatReadout {
                    objectName: "lossStat"
                    property real loss: sessionWindow.telemetry.loss === undefined ? -1 : sessionWindow.telemetry.loss
                    label: toolbar.vertical ? qsTr("Loss %") : qsTr("Loss")
                    value: {
                        if (!toolbar.vertical) return (loss < 0 ? "—" : loss.toFixed(3)) + "%"
                        if (loss < 0) return "—"
                        if (loss > 0 && loss < 0.01) return "<.01"
                        const rounded = loss.toFixed(2)
                        return rounded === "100.00" ? "100" : rounded
                    }
                    widthSample: "100.000%"
                    indicatorColor: {
                        if (!(loss > 0)) return "transparent"
                        const a = loss <= 5 ? theme.accent : theme.success
                        const b = loss <= 5 ? theme.success : theme.danger
                        const t = Math.min(1, loss <= 5 ? loss / 5 : (loss - 5) / 5)
                        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1)
                    }
                }
                StatReadout {
                    objectName: "rttStat"
                    readonly property real milliseconds: Number(sessionWindow.telemetry.rtt || 0)
                    label: "RTT"
                    value: milliseconds > 0 && isFinite(milliseconds) ?
                               (milliseconds > 999 ? ">999" : Math.round(milliseconds).toString()) : "—"
                    unit: "ms"
                    widthSample: ">999 ms"
                }
                RowLayout {
                    id: targetControls
                    readonly property string megabits: (sessionWindow.bitrateKbps / 1000).toFixed(1)
                    readonly property bool pending: sessionWindow.liveSession && bitrate.enabled && !sessionWindow.telemetry.bitrateConfirmed
                    readonly property int sampleWidth: Math.ceil(targetText.implicitWidth + targetWidthMetrics.advanceWidth) + 19
                    spacing: 2
                    ColumnLayout {
                        spacing: 0
                        TextMetrics {
                            id: targetWidthMetrics
                            font: targetValue.font
                            text: qsTr("%1 Mbps").arg((sessionWindow.maximumBitrateKbps / 1000).toFixed(1))
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredWidth: targetControls.sampleWidth
                            implicitHeight: targetText.implicitHeight
                            Divider { anchors.verticalCenterOffset: 6 }
                            Text {
                                id: targetText
                                objectName: "encoderTargetLabel"
                                x: toolbar.vertical ? (parent.width - width) / 2 : 0
                                text: qsTr("Encoder Target")
                                color: theme.detail
                                font.pixelSize: 13
                            }
                            StatusDot {
                                objectName: "bitratePending"
                                visible: targetControls.pending
                                anchors.left: targetText.right; anchors.leftMargin: 5
                                anchors.verticalCenter: targetText.verticalCenter
                                width: 6; height: 6; color: theme.warning
                            }
                            Text {
                                id: targetValue
                                objectName: "encoderTargetValue"
                                visible: !toolbar.vertical
                                anchors.right: parent.right
                                text: qsTr("%1 Mbps").arg(targetControls.megabits)
                                color: theme.textPrimary
                                font.pixelSize: 13; font.weight: Font.DemiBold
                                font.features: ({ "tnum": 1 })
                            }
                        }
                        Item {
                            id: sliderSlot
                            Layout.fillWidth: true
                            Layout.preferredWidth: targetControls.sampleWidth
                            Layout.preferredHeight: 16
                            T.Slider {
                                id: bitrate
                                objectName: "bitrateSlider"
                                anchors.centerIn: parent
                                orientation: toolbar.vertical ? Qt.Vertical : Qt.Horizontal
                                rotation: -toolbar.angle
                                width: toolbar.vertical ? sliderSlot.height : sliderSlot.width
                                height: toolbar.vertical ? sliderSlot.width : sliderSlot.height
                                from: sessionWindow.minimumBitrateKbps
                                to: sessionWindow.maximumBitrateKbps
                                stepSize: sessionWindow.bitrateStepKbps
                                value: sessionWindow.bitrateKbps
                                Accessible.name: qsTr("Encoder target bitrate")
                                focusPolicy: Qt.NoFocus
                                enabled: !sessionWindow.liveSession || !!sessionWindow.telemetry.bitrateEnabled
                                onMoved: sessionWindow.bitrateKbps = Math.round(value)
                                background: Rectangle {
                                    x: bitrate.horizontal ? 0 : (bitrate.width - width) / 2
                                    y: bitrate.horizontal ? (bitrate.height - height) / 2 : 0
                                    width: bitrate.horizontal ? bitrate.width : 5
                                    height: bitrate.horizontal ? 5 : bitrate.height
                                    radius: 2; color: theme.track
                                    Rectangle {
                                        width: bitrate.horizontal ? parent.width * bitrate.position : parent.width
                                        height: bitrate.horizontal ? parent.height : parent.height * bitrate.position
                                        x: bitrate.horizontal && bitrate.mirrored ? parent.width - width : 0
                                        y: parent.height - height
                                        radius: 2
                                        color: bitrate.enabled ? theme.focus : theme.border
                                    }
                                }
                                handle: Rectangle {
                                    implicitWidth: 12; implicitHeight: 12; radius: width / 2
                                    x: (bitrate.width - width) * (bitrate.horizontal ? bitrate.visualPosition : 0.5)
                                    y: (bitrate.height - height) * (bitrate.horizontal ? 0.5 : bitrate.visualPosition)
                                    color: !bitrate.enabled ? theme.textDisabled : bitrate.pressed ? theme.textPrimary : theme.accent
                                }
                            }
                        }
                    }
                    StatReadout {
                        objectName: "sideEncoderTarget"
                        visible: toolbar.vertical
                        label: ""
                        value: targetControls.megabits
                        unit: "Mbps"
                        widthSample: "999.9"
                    }
                }
                RowLayout {
                    id: controls
                    objectName: "toolbarControls"
                    spacing: 4
                    ToolButton {
                        objectName: "microphoneButton"
                        iconName: "microphoneIcon"
                        visible: !!sessionWindow.telemetry.microphoneSupported
                        // Green only after the Host acknowledges capture.
                        iconSource: sessionWindow.telemetry.microphoneState === 2 ? "icons/microphone-active.svg" : "icons/microphone.svg"
                        hint: ["Microphone off", "Starting microphone", "Microphone on", "Microphone unavailable"][sessionWindow.telemetry.microphoneState || 0]
                        onClicked: sessionWindow.toggleMicrophone()
                    }
                    ToolButton {
                        objectName: "cameraButton"
                        iconName: "cameraIcon"
                        visible: !!sessionWindow.telemetry.cameraSupported
                        iconSource: sessionWindow.telemetry.cameraState === 2 ? "icons/camera-active.svg" : "icons/camera.svg"
                        hint: ["Camera off", "Starting camera", "Camera on", "Camera unavailable"][sessionWindow.telemetry.cameraState || 0]
                        onClicked: sessionWindow.toggleCamera()
                    }
                    ToolButton {
                        objectName: "fullscreenButton"
                        iconName: "fullscreenIcon"
                        iconSource: sessionWindow.fullscreen ? "icons/fullscreen-exit.svg" : "icons/fullscreen-enter.svg"
                        hint: sessionWindow.fullscreen ? "Restore window" : "Enter fullscreen"
                        onClicked: sessionWindow.toggleFullscreen()
                    }
                    ToolButton {
                        id: displayMenuButton
                        objectName: "displayMenuButton"
                        iconName: "displayMenuIcon"
                        iconSource: "icons/display-menu.svg"
                        implicitWidth: 20
                        visible: sessionWindow.canSpanDisplays
                        hint: "Fullscreen displays"
                        onClicked: displayMenu.open()
                        Menu {
                            id: displayMenu
                            objectName: "displayMenu"
                            parent: surface
                            readonly property real along: toolbar.along(controls.x + displayMenuButton.x + displayMenuButton.width / 2)
                            x: Math.max(0, Math.min(toolbar.vertical ? toolbar.nextTo(width) : along - displayMenuButton.width / 2, surface.width - width))
                            y: toolbar.vertical ? Math.max(sessionWindow.toolbarTop, Math.min(along, surface.height - height)) : toolbar.y + toolbar.height
                            width: Math.max(singleDisplayItem.implicitWidth, spanDisplayItem.implicitWidth) + leftPadding + rightPadding
                            popupType: Popup.Item
                            padding: 6
                            background: Rectangle { color: theme.chrome; radius: theme.radiusMedium; border.color: theme.outline }

                            DisplayOption {
                                id: singleDisplayItem
                                objectName: "fullscreenThisMonitor"
                                text: qsTr("Fullscreen on this monitor")
                                checked: sessionWindow.fullscreen && !sessionWindow.spanningDisplays
                                onTriggered: Qt.callLater(function() { sessionWindow.fullscreenDisplays(false) })
                            }
                            DisplayOption {
                                id: spanDisplayItem
                                objectName: "fullscreenBothMonitors"
                                text: qsTr("Span both monitors")
                                checked: sessionWindow.fullscreen && sessionWindow.spanningDisplays
                                onTriggered: Qt.callLater(function() { sessionWindow.fullscreenDisplays(true) })
                            }
                        }
                    }
                    ToolButton {
                        objectName: "minimizeButton"
                        iconName: "minimizeIcon"
                        iconSource: "icons/minimize.svg"
                        hint: "Minimize"
                        onClicked: sessionWindow.minimize()
                    }
                    ToolButton {
                        objectName: "disconnectButton"
                        iconName: "disconnectIcon"
                        iconSource: "icons/close.svg"
                        hint: "Disconnect"
                        onClicked: sessionWindow.disconnectSession()
                    }
                }
            }
        }
    }

    Binding {
        target: sessionWindow
        property: "toolbarPopupOpen"
        value: displayMenu.visible || videoDetailsPopup.visible
    }
    Connections {
        target: sessionWindow
        function onDismissToolbarPopup() {
            if (videoDetailsPopup.visible) videoDetailsPopup.close()
            if (displayMenu.visible) displayMenu.close()
        }
    }

    Popup {
        id: videoDetailsPopup
        objectName: "videoDetailsPopup"
        parent: surface
        x: Math.max(0, Math.min(toolbar.vertical ? toolbar.nextTo(width) : toolbar.along(videoStat.x), surface.width - width))
        y: toolbar.vertical ? Math.max(sessionWindow.toolbarTop, Math.min(toolbar.along(videoStat.x + videoStat.width / 2), surface.height - height)) : toolbar.y + toolbar.height + 3
        width: Math.min(435, toolbar.vertical ? toolbar.sidePanelWidth : surface.width)
        height: Math.min(detailsColumn.implicitHeight + 2 * padding, Math.max(1, surface.height - (toolbar.vertical ? sessionWindow.toolbarTop : toolbar.y + toolbar.height + 3)))
        padding: 1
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
        background: Rectangle { color: theme.canvas; radius: theme.radiusMedium; border.color: theme.outline }
        contentItem: Flickable {
            clip: true
            contentWidth: width
            contentHeight: detailsColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ColumnLayout {
                id: detailsColumn
                width: parent.width
                spacing: 14
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 46
                    radius: theme.radiusMedium; color: theme.chrome
                    RowLayout {
                        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 10
                        spacing: 9
                        Image { source: "icons/video.svg"; sourceSize: Qt.size(44, 44); Layout.preferredWidth: 22; Layout.preferredHeight: 22 }
                        Label {
                            text: qsTr("Video details"); Layout.fillWidth: true; color: theme.textPrimary
                            font.weight: Font.DemiBold; font.pixelSize: 18; elide: Text.ElideRight
                        }
                        ToolButton {
                            iconName: "closeVideoDetailsIcon"; iconRotation: 0; iconSource: "icons/close.svg"
                            implicitWidth: 28; implicitHeight: 28
                            hint: qsTr("Close video details"); onClicked: videoDetailsPopup.close()
                        }
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: theme.outline }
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
                        required property int index
                        readonly property var fields: modelData[1].filter(field => field[1] !== undefined && field[1] !== null && String(field[1]) !== "")
                        visible: fields.length > 0
                        Layout.fillWidth: true
                        Layout.leftMargin: 16; Layout.rightMargin: 16
                        spacing: 6
                        RowLayout {
                            spacing: 8
                            Image {
                                source: ["icons/monitor.svg", "icons/video.svg", "icons/sliders-horizontal.svg"][detailGroup.index]
                                sourceSize: Qt.size(40, 40)
                                Layout.preferredWidth: 20; Layout.preferredHeight: 20
                            }
                            Label { text: detailGroup.modelData[0]; color: theme.textPrimary; font.pixelSize: 17; font.weight: Font.DemiBold }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: theme.hairline }
                        Repeater {
                            model: detailGroup.fields
                            RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                Label {
                                    text: modelData[0]; Layout.preferredWidth: Math.min(120, videoDetailsPopup.width * 0.35)
                                    wrapMode: Text.Wrap; color: theme.soft; font.pixelSize: 15
                                }
                                Label {
                                    text: String(modelData[1]); Layout.fillWidth: true; horizontalAlignment: Text.AlignRight
                                    textFormat: Text.PlainText; wrapMode: Text.Wrap; color: theme.textPrimary; font.pixelSize: 15
                                }
                            }
                        }
                    }
                }
                Label {
                    objectName: "videoDetailsUnavailable"
                    visible: !videoDetailsPopup.details.source
                    text: qsTr("The Host has not reported live video details.")
                    color: theme.detail; font.pixelSize: 16
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    Layout.leftMargin: 16; Layout.rightMargin: 16
                }
                Item { implicitHeight: 2 }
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
            width: Math.min(surface.width - 36, Math.max(414, recoveryRow.implicitWidth + 36))
            height: recoveryRow.implicitHeight + 32
            radius: theme.radiusMedium; color: theme.chrome; border.color: theme.outline
            RowLayout {
                id: recoveryRow
                anchors.fill: parent; anchors.margins: 16
                spacing: 11
                StatusDot { Layout.alignment: Qt.AlignTop; Layout.topMargin: 6; color: theme.warning }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 6
                    Label {
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                        text: qsTr("Waiting for workstation"); font.pixelSize: 17; font.weight: Font.DemiBold; color: theme.textPrimary
                    }
                    Label {
                        Layout.fillWidth: true; wrapMode: Text.Wrap
                        text: qsTr("Reconnecting automatically…"); font.pixelSize: 15; color: theme.detail
                    }
                }
                Button {
                    id: disconnect
                    objectName: "recoveryDisconnectButton"
                    text: qsTr("Disconnect")
                    topInset: 0; bottomInset: 0
                    leftPadding: 16; rightPadding: 16
                    implicitHeight: Math.max(38, contentItem.implicitHeight + 14)
                    contentItem: Text {
                        text: disconnect.text; color: theme.textPrimary; font.pixelSize: 16
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    }
                    background: Rectangle {
                        color: disconnect.down ? theme.surfaceHover : disconnect.hovered ? theme.controlHover : theme.control
                        border.color: disconnect.visualFocus ? theme.focus : theme.line
                        radius: theme.radiusSmall
                    }
                    onClicked: sessionWindow.disconnectSession()
                }
            }
        }
    }
}
