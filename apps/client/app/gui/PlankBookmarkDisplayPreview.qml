import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SystemProperties 1.0

ColumnLayout {
    id: root
    required property bool active
    required property bool macHost
    required property int hostLayout
    required property int leftModeIndex
    required property int rightModeIndex
    required property string clientDisplays
    required property bool nativeScaling
    required property bool windowed
    property var physicalLayout: ({})
    readonly property var request: ({
        layout: hostLayout, macHost: macHost, leftModeIndex: leftModeIndex, rightModeIndex: rightModeIndex,
        clientDisplays: clientDisplays, currentScreen: Screen.name,
        native: nativeScaling, windowed: windowed, physical: physicalLayout
    })
    property var geometry: ({})
    readonly property string streamResolution: dimensions(geometry.streamSize)
    spacing: 4
    function refresh() {
        if (active) geometry = SystemProperties.bookmarkDisplayPreview(request)
    }
    onActiveChanged: {
        if (active) Qt.callLater(refresh)
        else geometry = ({})
    }
    onRequestChanged: Qt.callLater(refresh)
    Connections {
        target: SystemProperties
        enabled: root.active
        function onClientDisplaysChanged() { Qt.callLater(root.refresh) }
    }
    function dimensions(size) {
        return size && size.width > 0 ? qsTr("%1 × %2").arg(size.width).arg(size.height) : ""
    }
    function percent(ratio) {
        const value = Math.round(ratio * 1000) / 10
        return qsTr("%1%").arg(value.toLocaleString(Qt.locale(), "f", Number.isInteger(value) ? 0 : 1))
    }
    function monitorDescription(index) {
        const host = geometry.hostRects?.[index]
        const stream = geometry.streamRects?.[index]
        if (!host || !stream) return ""
        return qsTr("Display %1. Host %2. Stream %3.").arg(index + 1)
            .arg(dimensions(host)).arg(dimensions(stream))
    }
    PlankTheme { id: theme }

    // Clip the sample desktop at each Client viewport, including across screen seams.
    component DesktopPicture: Item {
        id: picture
        readonly property real scaleX: root.geometry.streamSize?.width > 0 ? width / root.geometry.streamSize.width : 0
        readonly property real scaleY: root.geometry.streamSize?.height > 0 ? height / root.geometry.streamSize.height : 0
        Repeater {
            model: root.geometry.streamRects || []
            delegate: Rectangle {
                id: monitor
                required property rect modelData
                required property int index
                x: modelData.x * picture.scaleX
                y: modelData.y * picture.scaleY
                width: modelData.width * picture.scaleX
                height: modelData.height * picture.scaleY
                clip: true
                color: index % 2 ? theme.surfaceRaised : theme.accentSoft
                border.color: index % 2 ? theme.textSecondary : theme.accent
                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: monitor.index + 1; color: theme.textPrimary
                        font.pixelSize: 18; font.weight: Font.DemiBold
                        visible: monitor.width >= implicitWidth + 4 && monitor.height >= implicitHeight + 2
                        Accessible.ignored: true
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.dimensions(monitor.modelData)
                        font.pixelSize: 12; color: theme.textPrimary
                        visible: monitor.width >= implicitWidth + 8 && monitor.height >= 44
                        Accessible.ignored: true
                    }
                }
                HoverHandler { id: monitorHover }
                ToolTip.visible: monitorHover.hovered
                ToolTip.delay: 500
                ToolTip.text: root.monitorDescription(index)
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: width >= 470 ? 2 : 1
        columnSpacing: 16; rowSpacing: 4
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 200
            spacing: 4
            Label {
                id: heading
                text: qsTr("Session preview")
                color: theme.textPrimary; font.weight: Font.DemiBold
            }
            Label {
                id: caption
                Layout.fillWidth: true
                text: root.streamResolution
                    ? (root.windowed ? qsTr("Window ≈ %1") : qsTr("Fullscreen %1")).arg(root.dimensions(root.geometry.viewSize)) +
                      "\n" + qsTr("Stream %1").arg(root.streamResolution)
                    : root.dimensions(frame.canvas)
                font.pixelSize: 12; color: theme.textSecondary; wrapMode: Text.WordWrap
            }
            Label {
                id: scaleSummary
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.geometry.hostToStreamScale > 0 && root.geometry.streamToViewScale > 0
                    ? qsTr("Host → stream  %1\nStream → screen  %2")
                        .arg(root.percent(root.geometry.hostToStreamScale)).arg(root.percent(root.geometry.streamToViewScale))
                    : ""
                font.pixelSize: 12; color: theme.textSecondary; wrapMode: Text.WordWrap
            }
        }
        Item {
            id: frame
            Accessible.role: Accessible.Graphic
            Accessible.name: heading.text
            Accessible.description: [caption.text, scaleSummary.text, (root.geometry.streamRects || []).map((r, i) =>
                root.monitorDescription(i)).join(" "), notice.text]
                .filter(Boolean).join(". ")
            Layout.fillWidth: true
            Layout.preferredWidth: 400
            Layout.preferredHeight: 144
            readonly property var canvas: root.geometry.clientSize
            readonly property real factor: frame.canvas && frame.canvas.width > 0 && frame.canvas.height > 0
                ? Math.min(width / frame.canvas.width, height / frame.canvas.height) : 0
            Item {
                anchors.centerIn: parent
                width: frame.factor ? frame.canvas.width * frame.factor : 0
                height: frame.factor ? frame.canvas.height * frame.factor : 0
                Repeater {
                    model: root.geometry.screens || []
                    delegate: Item {
                        id: localScreen
                        required property var modelData
                        x: modelData.bounds.x * frame.factor; y: modelData.bounds.y * frame.factor
                        width: modelData.bounds.width * frame.factor; height: modelData.bounds.height * frame.factor
                        clip: true
                        Item {
                            visible: !!localScreen.modelData.viewport
                            x: visible ? localScreen.modelData.viewport.x * frame.factor : 0
                            y: visible ? localScreen.modelData.viewport.y * frame.factor : 0
                            width: visible ? localScreen.modelData.viewport.width * frame.factor : 0
                            height: visible ? localScreen.modelData.viewport.height * frame.factor : 0
                            clip: true
                            DesktopPicture {
                                visible: !!localScreen.modelData.picture
                                x: visible ? localScreen.modelData.picture.x * frame.factor : 0
                                y: visible ? localScreen.modelData.picture.y * frame.factor : 0
                                width: visible ? localScreen.modelData.picture.width * frame.factor : 0
                                height: visible ? localScreen.modelData.picture.height * frame.factor : 0
                            }
                        }
                    }
                }
            }
            Label {
                anchors.centerIn: parent; visible: !frame.factor || !root.geometry.hostRects?.length
                text: "—"; color: theme.textSecondary
            }
        }
    }
    Label {
        id: notice
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: [root.geometry.hostNotice, root.geometry.clientNotice].filter(Boolean).join("\n")
        visible: !!text
        color: theme.textSecondary; font.pixelSize: 12; wrapMode: Text.WordWrap
    }
}
