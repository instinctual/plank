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
    Layout.topMargin: 5
    Layout.bottomMargin: 5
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

    component Metric: RowLayout {
        id: metric
        required property string title
        required property string value
        readonly property string description: visible && value ? qsTr("%1 %2").arg(title).arg(value) : ""
        property int textSize: 15
        Layout.fillWidth: true
        Layout.minimumHeight: textSize === 15 ? 25 : 22
        Label {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: metric.title
            font.pixelSize: metric.textSize
            color: theme.soft
            wrapMode: Text.Wrap
        }
        Label {
            text: metric.value
            font.pixelSize: metric.textSize
            color: theme.textPrimary
        }
    }

    // Clip the sample desktop at each Client viewport, including across screen seams.
    component DesktopPicture: Item {
        id: picture
        readonly property real scaleX: root.geometry.streamSize?.width > 0 ? width / root.geometry.streamSize.width : 0
        readonly property real scaleY: root.geometry.streamSize?.height > 0 ? height / root.geometry.streamSize.height : 0
        Repeater {
            model: root.geometry.streamRects || []
            delegate: Item {
                id: monitor
                required property rect modelData
                required property int index
                readonly property color ink: index % 2 ? theme.soft : theme.focus
                x: modelData.x * picture.scaleX
                y: modelData.y * picture.scaleY
                width: modelData.width * picture.scaleX
                height: modelData.height * picture.scaleY
                Rectangle {
                    visible: frame.showStands
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height - 2
                    width: Math.min(19, parent.width * 0.16)
                    height: 12
                    color: monitor.ink
                }
                Rectangle {
                    visible: frame.showStands
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height + 8
                    width: Math.min(62, parent.width * 0.56)
                    height: 4
                    radius: 1
                    color: monitor.ink
                }
                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: monitor.x > 0 ? 2 : 0
                    anchors.rightMargin: monitor.x + monitor.width < picture.width - 0.5 ? 2 : 0
                    radius: theme.radiusSmall
                    color: monitor.index % 2 ? theme.tableHead : theme.selected
                    border.width: 2
                    border.color: monitor.ink
                    Rectangle {
                        visible: parent.width > 16 && parent.height > 35
                        x: 4; y: 4
                        width: Math.max(0, parent.width - 8); height: 5
                        radius: 1; color: monitor.ink; opacity: 0.68
                    }
                }
                Column {
                    anchors.centerIn: parent
                    spacing: 3
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: monitor.index + 1
                        color: monitor.index % 2 ? theme.textPrimary : theme.accent
                        font.pixelSize: monitor.height >= 54 ? 28 : 18
                        font.weight: Font.Bold
                        visible: monitor.width >= implicitWidth + 10 && monitor.height >= implicitHeight + 12
                        Accessible.ignored: true
                    }
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.dimensions(monitor.modelData)
                        font.pixelSize: 14
                        color: monitor.index % 2 ? theme.detail : theme.selectedDetail
                        visible: monitor.width >= implicitWidth + 16 && monitor.height >= 74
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
        columnSpacing: 40; rowSpacing: 8
        ColumnLayout {
            Layout.fillWidth: parent.columns === 1
            Layout.preferredWidth: 240
            spacing: 5
            Label {
                id: heading
                text: qsTr("Session preview")
                color: theme.textPrimary
                font.pixelSize: 17
                font.weight: Font.Bold
                Layout.minimumHeight: 28
                verticalAlignment: Text.AlignVCenter
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Metric {
                    id: view
                    objectName: "bookmarkViewSize"
                    title: !root.streamResolution ? qsTr("Client displays") :
                           root.windowed ? qsTr("Window ≈") : qsTr("Fullscreen")
                    value: root.streamResolution ? root.dimensions(root.geometry.viewSize) : root.dimensions(frame.canvas)
                }
                Metric {
                    id: stream
                    objectName: "bookmarkStreamSize"
                    visible: !!root.streamResolution
                    title: qsTr("Stream")
                    value: root.streamResolution
                }
            }
            ColumnLayout {
                id: scaleSummary
                Layout.fillWidth: true
                spacing: 0
                visible: root.geometry.hostToStreamScale > 0 && root.geometry.streamToViewScale > 0
                Metric {
                    id: hostScale
                    objectName: "bookmarkHostScale"
                    title: qsTr("Host → stream")
                    value: scaleSummary.visible ? root.percent(root.geometry.hostToStreamScale) : ""
                    textSize: 14
                }
                Metric {
                    id: screenScale
                    objectName: "bookmarkScreenScale"
                    title: qsTr("Stream → screen")
                    value: scaleSummary.visible ? root.percent(root.geometry.streamToViewScale) : ""
                    textSize: 14
                }
            }
        }
        Item {
            id: frame
            Accessible.role: Accessible.Graphic
            Accessible.name: heading.text
            Accessible.description: [view.description, stream.description, hostScale.description, screenScale.description,
                (root.geometry.streamRects || []).map((r, i) =>
                root.monitorDescription(i)).join(" "), notice.text]
                .filter(Boolean).join(". ")
            Layout.fillWidth: true
            Layout.preferredWidth: 400
            Layout.preferredHeight: 148
            Layout.minimumHeight: 144
            readonly property var canvas: root.geometry.clientSize
            // Keep the exact viewport clips when a desktop spans multiple Client screens.
            readonly property bool showStands: root.geometry.screens?.length === 1 &&
                (root.geometry.streamRects || []).every(rect => rect.y === 0)
            readonly property int standHeight: showStands ? 12 : 0
            readonly property real factor: frame.canvas && frame.canvas.width > 0 && frame.canvas.height > 0
                ? Math.min(width / frame.canvas.width, (height - standHeight - 10) / frame.canvas.height) : 0
            Item {
                anchors.centerIn: parent
                width: frame.factor ? frame.canvas.width * frame.factor : 0
                height: frame.factor ? frame.canvas.height * frame.factor + frame.standHeight : 0
                Repeater {
                    model: root.geometry.screens || []
                    delegate: Item {
                        id: localScreen
                        required property var modelData
                        x: modelData.bounds.x * frame.factor; y: modelData.bounds.y * frame.factor
                        width: modelData.bounds.width * frame.factor
                        height: modelData.bounds.height * frame.factor + frame.standHeight
                        clip: true
                        Item {
                            visible: !!localScreen.modelData.viewport
                            x: visible ? localScreen.modelData.viewport.x * frame.factor : 0
                            y: visible ? localScreen.modelData.viewport.y * frame.factor : 0
                            width: visible ? localScreen.modelData.viewport.width * frame.factor : 0
                            height: visible ? localScreen.modelData.viewport.height * frame.factor + frame.standHeight : 0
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
        color: theme.detail; font.pixelSize: 14; wrapMode: Text.WordWrap
    }
}
