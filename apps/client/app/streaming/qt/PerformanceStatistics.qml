import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: panel
    required property var snapshot
    required property var details
    required property string bookmark
    signal dismiss()
    PlankTheme { id: theme }
    property bool expanded: false
    function metric(key, precision, unit) {
        const value = snapshot[key]
        return value === undefined || !Number.isFinite(value) || value < 0 ? "—" : Number(value).toFixed(precision) + (unit ? " " + unit : "")
    }
    function hostTimes() {
        return snapshot.hostAvgMs === undefined ? "—" : [snapshot.hostMinMs, snapshot.hostMaxMs, snapshot.hostAvgMs].map(v => v.toFixed(1)).join(" / ") + " ms"
    }
    implicitWidth: 384
    implicitHeight: heading.height + body.implicitHeight + 24
    color: theme.surface
    border.color: theme.border
    radius: 8
    clip: true
    onVisibleChanged: if (!visible) expanded = false

    RowLayout {
        id: heading
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.margins: 10
        spacing: 8
        Image { source: "icons/activity.svg"; Layout.preferredWidth: 17; Layout.preferredHeight: 17 }
        Label { text: qsTr("Performance statistics"); font.pixelSize: 15; font.weight: Font.DemiBold; color: theme.textPrimary; Layout.fillWidth: true }
        ToolButton {
            objectName: "closePerformanceStatistics"
            implicitWidth: 27; implicitHeight: 26; focusPolicy: Qt.NoFocus
            icon.source: "icons/close.svg"; icon.width: 15; icon.height: 15; icon.color: theme.textSecondary
            Accessible.name: qsTr("Hide performance statistics")
            onClicked: panel.dismiss()
        }
    }
    ScrollView {
        id: scroll
        anchors { left: parent.left; right: parent.right; top: heading.bottom; bottom: parent.bottom; margins: 11 }
        contentWidth: availableWidth
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ColumnLayout {
            id: body
            width: scroll.availableWidth
            spacing: 7
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: panel.snapshot.width ? qsTr("%1 × %2").arg(panel.snapshot.width).arg(panel.snapshot.height) : qsTr("Waiting for video measurements…")
                font.pixelSize: 14; font.weight: Font.DemiBold; color: theme.textPrimary
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.Wrap; visible: text.length > 0
                text: panel.details.format || [panel.snapshot.codec, panel.snapshot.identityBits ? qsTr("RGB identity") : ""].filter(Boolean).join(" · ")
                textFormat: Text.PlainText; color: theme.textSecondary; font.pixelSize: 12
            }
            component MetricGroup: ColumnLayout {
                id: group
                required property string headingText
                required property var labels
                required property var values
                Layout.fillWidth: true
                spacing: 3
                Rectangle { Layout.fillWidth: true; height: 1; color: theme.borderSubtle }
                Label { text: headingText; Layout.topMargin: 4; font.pixelSize: 12; font.weight: Font.DemiBold; color: theme.textSecondary }
                Row {
                    Layout.fillWidth: true
                    Repeater {
                        model: group.labels
                        Column {
                            required property string modelData
                            required property int index
                            width: group.width / Math.max(1, group.labels.length)
                            spacing: 1
                            Label { text: modelData; font.pixelSize: 11; color: theme.textSecondary }
                            Label { text: group.values[index]; font.features: ({ "tnum": 1 }); font.pixelSize: 14; font.weight: Font.DemiBold; color: theme.textPrimary }
                        }
                    }
                }
            }
            MetricGroup {
                headingText: qsTr("Incoming video packet loss")
                labels: [qsTr("Before FEC"), qsTr("After FEC")]
                values: [panel.metric("beforeFec", 3, "%"), panel.metric("afterFec", 3, "%")]
            }
            MetricGroup {
                headingText: qsTr("Frame rate")
                labels: [qsTr("Received"), qsTr("Decoded"), qsTr("Rendered")]
                values: [panel.metric("receivedFps", 2, "fps"), panel.metric("decodedFps", 2, "fps"), panel.metric("renderedFps", 2, "fps")]
            }
            MetricGroup {
                headingText: qsTr("Frame time")
                labels: [qsTr("Decode"), qsTr("Queue"), qsTr("Render incl. V-sync")]
                values: [panel.metric("decodeMs", 2, "ms"), panel.metric("queueMs", 2, "ms"), panel.metric("renderMs", 2, "ms")]
            }
            MetricGroup {
                headingText: qsTr("Transport")
                labels: [qsTr("Video received"), qsTr("Round trip")]
                values: [panel.metric("videoMbps", 2, "Mbps"), panel.snapshot.rtt > 0 ? panel.metric("rtt", 0, "ms") : "—"]
            }
            Button {
                text: panel.expanded ? qsTr("Fewer statistics") : qsTr("More statistics")
                flat: true; focusPolicy: Qt.NoFocus
                onClicked: panel.expanded = !panel.expanded
            }
            GridLayout {
                visible: panel.expanded; columns: 2; Layout.fillWidth: true
                Repeater {
                    model: [qsTr("Capture source"), panel.details.source || panel.bookmark || "—",
                            qsTr("Encoder"), panel.details.encoder || "—",
                            qsTr("Presentation precision"), panel.snapshot.identityBits ? qsTr("%1-bit RGB identity").arg(panel.snapshot.identityBits) : "—",
                            qsTr("Host processing (min / max / avg)"), panel.hostTimes(),
                            qsTr("Client queue drops"), panel.metric("queueDropsPercent", 2, "%"),
                            qsTr("Render / overflow drops"), panel.metric("renderDrops", 0, "") + " / " + panel.metric("overflowDrops", 0, "")]
                    Label {
                        required property int index
                        required property var modelData
                        Layout.fillWidth: true; text: modelData; textFormat: Text.PlainText; wrapMode: Text.Wrap
                        horizontalAlignment: index % 2 ? Text.AlignRight : Text.AlignLeft
                        color: index % 2 ? theme.textPrimary : theme.textSecondary; font.pixelSize: 12
                    }
                }
            }
        }
    }
}
