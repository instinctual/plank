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
    readonly property real pendingCaptionHeight: views.columns === 1
        ? hostView.pendingCaptionHeight + clientView.pendingCaptionHeight
        : Math.max(hostView.pendingCaptionHeight, clientView.pendingCaptionHeight)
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

    // The two views share the same sample desktop. The Client view clips it at
    // each viewport, including when a Host display crosses a Client screen seam.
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

    component View: ColumnLayout {
        id: view
        required property bool client
        readonly property var canvas: client ? root.geometry.clientSize : root.geometry.hostSize
        readonly property string resolution: root.dimensions(client ? root.geometry.streamSize : canvas)
        // At launcher startup the preview has no geometry yet. Leave room for
        // the two-line stream and window dimensions at this font size.
        readonly property real pendingCaptionHeight: Math.max(0, 2 * captionMetrics.lineSpacing - caption.implicitHeight)
        FontMetrics { id: captionMetrics; font: caption.font }
        Layout.fillWidth: true
        Layout.preferredWidth: 1
        spacing: 3
        Label {
            text: view.client ? qsTr("Client view") : qsTr("Host desktop")
            color: theme.textPrimary; font.weight: Font.DemiBold
        }
        Item {
            id: frame
            Accessible.role: Accessible.Graphic
            Accessible.name: view.client ? qsTr("Client view, stream %1").arg(view.resolution) :
                                          qsTr("Host desktop %1").arg(view.resolution)
            Accessible.description: view.client ? (root.geometry.clientNotice || "") :
                (root.geometry.hostRects || []).map((r, i) =>
                    qsTr("Display %1, %2 × %3").arg(i + 1).arg(r.width).arg(r.height)).join(". ")
            Layout.fillWidth: true
            Layout.preferredHeight: 76
            readonly property real factor: view.canvas && view.canvas.width > 0 && view.canvas.height > 0
                ? Math.min(width / view.canvas.width, height / view.canvas.height) : 0
            Item {
                anchors.centerIn: parent
                width: frame.factor ? view.canvas.width * frame.factor : 0
                height: frame.factor ? view.canvas.height * frame.factor : 0
                DesktopPicture { anchors.fill: parent; visible: !view.client }
                Repeater {
                    model: view.client ? (root.geometry.screens || []) : []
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
        Label {
            id: caption
            Layout.fillWidth: true
            text: !view.resolution ? (view.client ? root.dimensions(view.canvas) : "") : !view.client ? view.resolution :
                (root.windowed ? qsTr("Window ≈ %1 · Stream %2") : qsTr("%1 · Stream %2"))
                    .arg(root.dimensions(root.geometry.viewSize)).arg(view.resolution)
            font.pixelSize: 12; color: theme.textSecondary; wrapMode: Text.WordWrap
        }
    }
    GridLayout {
        id: views
        Layout.fillWidth: true
        columns: width < 350 ? 1 : 2
        columnSpacing: 16; rowSpacing: 7
        View { id: hostView; client: false }
        View { id: clientView; client: true }
    }
    Label {
        Layout.fillWidth: true
        text: [root.geometry.hostNotice, root.geometry.clientNotice].filter(Boolean).join("\n")
        visible: !!text
        color: theme.textSecondary; font.pixelSize: 12; wrapMode: Text.WordWrap
    }
}
