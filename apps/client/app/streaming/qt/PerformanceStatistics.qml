import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Rectangle {
    id: panel
    required property var snapshot
    required property var details
    required property string bookmark
    signal dismiss()
    signal moveRequested(real left, real top)
    PlankTheme { id: theme }
    property bool expanded: false
    readonly property int inset: 12
    readonly property int headingGap: 8
    function metric(key, precision, unit) {
        const value = snapshot[key]
        return value === undefined || !Number.isFinite(value) || value < 0 ? "—" : Number(value).toFixed(precision) + (unit ? " " + unit : "")
    }
    function hostTimes() {
        const times = [snapshot.hostMinMs, snapshot.hostMaxMs, snapshot.hostAvgMs]
        return times.every(v => Number.isFinite(v) && v >= 0) ? times.map(v => v.toFixed(1)).join(" / ") + " ms" : "—"
    }
    // Only a change in line count should resize a row. Let the text change
    // its natural width without invalidating the surrounding Qt layout.
    component ValueCell: Item {
        id: cell
        required property string value
        property bool rightAligned: false
        implicitHeight: reading.implicitHeight
        Text {
            id: reading
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            text: cell.value
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            horizontalAlignment: cell.rightAligned ? Text.AlignRight : Text.AlignLeft
            font.pixelSize: cell.rightAligned ? 12 : 14
            font.weight: cell.rightAligned ? Font.Normal : Font.DemiBold
            font.features: ({ "tnum": 1 })
            color: theme.textPrimary
        }
    }
    implicitWidth: expanded ? 448 : 384
    implicitHeight: 2 * inset + heading.implicitHeight + headingGap + body.implicitHeight
    color: theme.surface
    border.color: theme.border
    radius: 8
    clip: true
    RowLayout {
        id: heading
        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
        anchors.margins: panel.inset
        spacing: 8
        Item {
            Layout.fillWidth: true
            implicitHeight: title.implicitHeight
            RowLayout {
                id: title
                anchors.fill: parent; spacing: 8
                Image { source: "icons/activity.svg"; Layout.preferredWidth: 17; Layout.preferredHeight: 17 }
                Label {
                    text: qsTr("Performance statistics"); font.pixelSize: 15; font.weight: Font.DemiBold
                    color: theme.textPrimary; Layout.fillWidth: true; elide: Text.ElideRight
                }
            }
            MouseArea {
                objectName: "statisticsDragHandle"
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point offset
                onPressed: mouse => { offset = mapToItem(panel, mouse.x, mouse.y) }
                onPositionChanged: mouse => {
                    if (!pressed) return
                    const pointer = mapToItem(panel.parent, mouse.x, mouse.y)
                    panel.moveRequested(pointer.x - offset.x, pointer.y - offset.y)
                }
            }
        }
        ToolButton {
            objectName: "closePerformanceStatistics"
            implicitWidth: 27; implicitHeight: 26; focusPolicy: Qt.NoFocus
            icon.source: "icons/close.svg"; icon.width: 15; icon.height: 15; icon.color: theme.textSecondary
            Accessible.name: qsTr("Hide performance statistics")
            onClicked: panel.dismiss()
        }
    }
    Flickable {
        id: scroll
        objectName: "statisticsViewport"
        anchors { left: parent.left; right: parent.right; top: heading.bottom; bottom: parent.bottom; margins: panel.inset; topMargin: panel.headingGap }
        contentWidth: width
        contentHeight: body.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        clip: true
        ScrollBar.vertical: ScrollBar { policy: scroll.interactive ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
        ColumnLayout {
            id: body
            objectName: "statisticsBody"
            width: Math.max(1, scroll.width - 8)
            spacing: 7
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
                            Label { width: parent.width; wrapMode: Text.Wrap; text: modelData; font.pixelSize: 11; color: theme.textSecondary }
                            ValueCell { width: parent.width; value: group.values[index] }
                        }
                    }
                }
            }
            MetricGroup {
                headingText: qsTr("Transport")
                labels: [qsTr("Video received"), qsTr("Round trip")]
                values: [panel.metric("videoMbps", 2, "Mbps"), panel.snapshot.rtt > 0 ? panel.metric("rtt", 0, "ms") : "—"]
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
            Button {
                objectName: "expandPerformanceStatistics"
                text: panel.expanded ? qsTr("Fewer statistics") : qsTr("More statistics")
                flat: true; focusPolicy: Qt.NoFocus
                onClicked: panel.expanded = !panel.expanded
            }
            ColumnLayout {
                objectName: "statisticsDetails"
                visible: panel.expanded
                Layout.fillWidth: true
                spacing: 4
                component DetailRow: RowLayout {
                    id: detail
                    required property string label
                    required property string value
                    visible: value.length > 0
                    Layout.fillWidth: true
                    spacing: 10
                    Label {
                        Layout.preferredWidth: Math.min(178, body.width * 0.45); Layout.minimumWidth: 0
                        text: detail.label; wrapMode: Text.Wrap; color: theme.textSecondary; font.pixelSize: 12
                    }
                    ValueCell {
                        Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 0
                        rightAligned: true
                        value: detail.value
                    }
                }
                DetailRow {
                    label: panel.details.source ? qsTr("Capture source") : qsTr("Bookmark capture")
                    value: panel.details.source || panel.bookmark || "—"
                }
                DetailRow { label: qsTr("Encoder"); value: panel.details.encoder || "—" }
                DetailRow {
                    label: qsTr("Presentation precision")
                    value: panel.expanded && panel.snapshot.identityBits ? qsTr("%1-bit RGB identity").arg(panel.snapshot.identityBits) : "—"
                }
                DetailRow { label: qsTr("Host processing (min / max / avg)"); value: panel.expanded ? panel.hostTimes() : "" }
                DetailRow { label: qsTr("Client queue drops"); value: panel.expanded ? panel.metric("queueDropsPercent", 2, "%") : "" }
                DetailRow {
                    objectName: "lastStatisticsRow"
                    label: qsTr("Render / overflow drops")
                    value: panel.expanded ? panel.metric("renderDrops", 0, "") + " / " + panel.metric("overflowDrops", 0, "") : ""
                }
            }
        }
    }
}
