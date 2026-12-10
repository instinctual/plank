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
    PlankTheme { id: theme }

    // Clip the sample desktop at each Client viewport, including across screen seams.
    component DesktopPicture: Rectangle {
        id: picture
        color: theme.canvas
        readonly property real scaleX: root.geometry.hostSize?.width > 0 ? width / root.geometry.hostSize.width : 0
        readonly property real scaleY: root.geometry.hostSize?.height > 0 ? height / root.geometry.hostSize.height : 0
        Repeater {
            model: root.geometry.hostRects || []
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
                Rectangle {
                    x: parent.width * 0.12; y: parent.height * 0.18
                    width: parent.width * 0.76; height: parent.height * 0.64
                    color: theme.field
                    Rectangle {
                        width: parent.width; height: parent.height * 0.14
                        color: monitor.border.color; opacity: 0.6
                    }
                    Label {
                        anchors.centerIn: parent
                        text: monitor.index + 1; color: theme.textPrimary; font.pixelSize: 12
                        visible: parent.width >= 16 && parent.height >= 21
                        Accessible.ignored: true
                    }
                }
            }
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: width >= 470 ? 2 : 1
        columnSpacing: 16; rowSpacing: 4
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 1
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
                    ? (root.windowed ? qsTr("Window ≈ %1 · Stream %2") : qsTr("Fullscreen %1 · Stream %2"))
                        .arg(root.dimensions(root.geometry.viewSize)).arg(root.streamResolution)
                    : root.dimensions(frame.canvas)
                font.pixelSize: 12; color: theme.textSecondary; wrapMode: Text.WordWrap
            }
        }
        Item {
            id: frame
            Accessible.role: Accessible.Graphic
            Accessible.name: heading.text
            Accessible.description: [caption.text, (root.geometry.hostRects || []).map((r, i) =>
                qsTr("Display %1, %2 × %3").arg(i + 1).arg(r.width).arg(r.height)).join(". "), notice.text]
                .filter(Boolean).join(". ")
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.preferredHeight: 76
            readonly property var canvas: root.geometry.clientSize
            readonly property real factor: frame.canvas && frame.canvas.width > 0 && frame.canvas.height > 0
                ? Math.min(width / frame.canvas.width, height / frame.canvas.height) : 0
            Item {
                anchors.centerIn: parent
                width: frame.factor ? frame.canvas.width * frame.factor : 0
                height: frame.factor ? frame.canvas.height * frame.factor : 0
                Repeater {
                    model: root.geometry.screens || []
                    delegate: Rectangle {
                        id: localScreen
                        required property var modelData
                        x: modelData.bounds.x * frame.factor; y: modelData.bounds.y * frame.factor
                        width: modelData.bounds.width * frame.factor; height: modelData.bounds.height * frame.factor
                        color: theme.surfaceHover
                        clip: true
                        Rectangle {
                            visible: !!localScreen.modelData.viewport
                            x: visible ? localScreen.modelData.viewport.x * frame.factor : 0
                            y: visible ? localScreen.modelData.viewport.y * frame.factor : 0
                            width: visible ? localScreen.modelData.viewport.width * frame.factor : 0
                            height: visible ? localScreen.modelData.viewport.height * frame.factor : 0
                            color: "black"; clip: true
                            DesktopPicture {
                                visible: !!localScreen.modelData.picture
                                x: visible ? localScreen.modelData.picture.x * frame.factor : 0
                                y: visible ? localScreen.modelData.picture.y * frame.factor : 0
                                width: visible ? localScreen.modelData.picture.width * frame.factor : 0
                                height: visible ? localScreen.modelData.picture.height * frame.factor : 0
                            }
                        }
                        Rectangle { anchors.fill: parent; color: "transparent"; border.color: theme.border }
                    }
                }
            }
            Label {
                anchors.centerIn: parent; visible: !frame.factor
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
