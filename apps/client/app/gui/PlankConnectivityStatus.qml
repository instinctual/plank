import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import ConnectivityMonitor 1.0

NavigableToolButton {
    id: control
    required property var monitor
    readonly property string key: monitor.vpn ? "vpn" : "internet"
    readonly property string statusText: qsTr("%1: %2").arg(monitor.name).arg(monitor.resultText)
    objectName: key + "Status"
    readonly property var launcherWindow: control.Window.window
    readonly property bool checksVisible: visible && !!launcherWindow && launcherWindow.visible &&
        launcherWindow.visibility !== Window.Minimized &&
        Qt.application.state !== Qt.ApplicationHidden && Qt.application.state !== Qt.ApplicationSuspended

    // Only this visible launcher indicator enables its probes. Focus in a
    // streaming window does not make this launcher visible again.
    Binding {
        target: control.monitor
        property: "windowVisible"
        value: control.checksVisible
        restoreMode: Binding.RestoreBindingOrValue
    }
    Binding {
        target: control.monitor
        property: "summaryVisible"
        value: pingDialog.visible
        restoreMode: Binding.RestoreBindingOrValue
    }
    function colorForState(state) {
        return state === ConnectivityMonitor.Reachable ? theme.success :
               state === ConnectivityMonitor.NoResponse || state === ConnectivityMonitor.DnsFailed ? theme.danger :
               state === ConnectivityMonitor.Partial || state === ConnectivityMonitor.Unavailable ? theme.warning :
               theme.textSecondary
    }
    readonly property color statusColor: colorForState(monitor.state)
    visible: monitor.state !== ConnectivityMonitor.Disabled
    hoverEnabled: true
    padding: 6
    topPadding: compact ? 2 : 6
    bottomPadding: topPadding
    // Reserve room for the one-line label even while a compact layout is
    // showing two lines. Sizing against the wrapped text would oscillate.
    TextMetrics { id: natural; text: control.statusText; font: control.font }
    readonly property int oneLineWidth: Math.ceil(natural.advanceWidth) + 9 + 6 + leftPadding + rightPadding
    readonly property bool compact: width < oneLineWidth
    implicitWidth: oneLineWidth
    font.pixelSize: 16
    font.weight: Font.Medium
    implicitHeight: implicitContentHeight + topPadding + bottomPadding
    Accessible.role: Accessible.Button
    Accessible.name: qsTr("%1. Show ping results").arg(statusText)
    Accessible.description: monitor.detail

    PlankTheme { id: theme }
    contentItem: RowLayout {
        spacing: 6
        PlankStatusDot {
            tone: control.statusColor
            hollow: control.monitor.state === ConnectivityMonitor.Checking
        }
        Label {
            objectName: control.key + "StatusLabel"
            text: control.compact ? control.monitor.name + "\n" + control.monitor.resultText : control.statusText
            textFormat: Text.PlainText
            Layout.minimumWidth: 0
            Layout.fillWidth: true
            elide: Text.ElideRight
            color: theme.detail
            font.pixelSize: control.compact ? 14 : 16
            font.weight: control.font.weight
        }
    }
    ToolTip.visible: hovered
    ToolTip.delay: 500
    ToolTip.text: monitor.detail + "\n" + qsTr("Click to view live ping results.")
    onClicked: pingDialog.open()

    NavigableDialog {
        id: pingDialog
        objectName: control.key + "SummaryDialog"
        title: control.monitor.vpn ? qsTr("VPN Connectivity") : qsTr("Internet Connectivity")
        headingIcon: "qrc:/res/interface/activity.svg"
        showCloseButton: true
        modal: true
        focus: true
        padding: 20
        topPadding: 16
        bottomPadding: 8
        width: Math.max(0, Math.min(control.monitor.vpn ? 728 : 537, parent.width - 32))
        verticalMargin: 16
        closePolicy: Popup.CloseOnEscape
        onClosed: control.forceActiveFocus()

        component ResultRow: Rectangle {
            id: row
            property var result
            readonly property bool heading: !result
            readonly property real rtt: result?.roundTripMs ?? -1
            required property int index
            Layout.fillWidth: true
            implicitHeight: heading ? 37 : Math.max(43, fields.implicitHeight + 14)
            readonly property bool vpn: control.monitor.vpn
            readonly property bool stacked: vpn && pingDialog.width < 656
            readonly property bool noAddress: result?.state === ConnectivityMonitor.DnsFailed
            color: heading ? theme.tableHead : index % 2 ? theme.rowAlt : theme.row

            GridLayout {
                id: fields
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                columns: row.stacked || !row.vpn ? 3 : 4
                columnSpacing: 10
                rowSpacing: 6
                Label {
                    visible: !row.heading || !row.stacked
                    Layout.columnSpan: row.stacked ? 3 : 1
                    objectName: row.heading ? "" : control.key + "SummaryAddress" + row.index
                    text: row.heading ? (row.vpn ? qsTr("Target") : qsTr("Address")) : row.result.address
                    textFormat: Text.PlainText
                    color: row.heading ? theme.detail : theme.textPrimary
                    font.pixelSize: 16
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: row.vpn ? Text.WrapAnywhere : Text.NoWrap
                    elide: row.vpn ? Text.ElideNone : Text.ElideRight
                }
                RowLayout {
                    visible: row.vpn
                    Layout.fillWidth: row.stacked
                    Layout.preferredWidth: row.stacked ? 1 : 95
                    spacing: 8
                    PlankStatusDot {
                        visible: !row.heading && row.result.usesDns
                        tone: row.noAddress ? theme.danger : hollow ? theme.soft : theme.success
                        hollow: row.result?.state === ConnectivityMonitor.Checking
                    }
                    Label {
                        objectName: row.heading ? "" : control.key + "SummaryDns" + row.index
                        text: row.heading ? qsTr("DNS") : row.result.dns
                        textFormat: Text.PlainText
                        color: row.heading ? theme.detail : theme.textPrimary
                        font.pixelSize: 16
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        elide: Text.ElideRight
                    }
                }
                RowLayout {
                    Layout.fillWidth: row.stacked
                    Layout.preferredWidth: row.stacked ? 1 : row.vpn ? 126 : 144
                    spacing: 8
                    PlankStatusDot {
                        visible: !row.heading && !row.noAddress
                        tone: row.heading ? theme.soft : control.colorForState(row.result.state)
                        hollow: row.result?.state === ConnectivityMonitor.Checking
                    }
                    Label {
                        objectName: row.heading ? "" : control.key + "SummaryStatus" + row.index
                        text: row.heading ? (row.vpn ? qsTr("Ping") : qsTr("Status")) : row.result.status
                        textFormat: Text.PlainText
                        color: row.heading ? theme.detail : theme.textPrimary
                        font.pixelSize: 16
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                    }
                }
                Label {
                    objectName: row.heading ? "" : control.key + "SummaryRtt" + row.index
                    text: row.heading ? (row.vpn ? qsTr("RTT") : qsTr("Round-trip time")) :
                          row.rtt < 0 ? "—" : row.rtt < 1 ? qsTr("<1 ms") :
                          qsTr("%1 ms").arg(Math.round(row.rtt))
                    textFormat: Text.PlainText
                    color: row.heading ? theme.detail : theme.textPrimary
                    font.pixelSize: 16
                    horizontalAlignment: Text.AlignRight
                    Layout.fillWidth: false
                    Layout.preferredWidth: row.vpn ? 80 : 142
                    elide: Text.ElideRight
                }
            }
        }

        contentItem: ColumnLayout {
            spacing: 0
            ResultRow { index: -1 }
            ScrollView {
                id: resultsScroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: resultsColumn.implicitHeight
                Layout.maximumHeight: resultsColumn.implicitHeight
                Layout.minimumHeight: 0
                clip: true
                contentWidth: availableWidth
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                ColumnLayout {
                    id: resultsColumn
                    width: resultsScroll.availableWidth
                    spacing: 0
                    Repeater {
                        model: control.monitor.summaryResults
                        ResultRow {
                            required property var modelData
                            objectName: control.key + "SummaryRow" + index
                            result: modelData
                        }
                    }
                }
            }
            RowLayout {
                visible: !!control.monitor.summaryError
                Layout.fillWidth: true
                Layout.topMargin: 12
                spacing: 8
                PlankStatusDot { tone: theme.warning }
                Label {
                    objectName: control.key + "SummaryError"
                    text: control.monitor.summaryError
                    textFormat: Text.PlainText
                    color: theme.detail
                    font.pixelSize: 16
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }

        footer: PlankDialogActions {
            PlankButton {
                objectName: control.key + "SummaryClose"
                text: qsTr("Close")
                primary: true
                implicitWidth: Math.max(108, contentItem.implicitWidth + leftPadding + rightPadding)
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                onClicked: pingDialog.close()
            }
        }
    }
}
