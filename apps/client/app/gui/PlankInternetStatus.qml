import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15
import QtQuick.Window 2.15
import InternetConnectivity 1.0

NavigableToolButton {
    id: control
    objectName: "internetStatus"
    required property var monitor
    readonly property var launcherWindow: control.Window.window
    readonly property bool checksVisible: !!launcherWindow && launcherWindow.visible &&
        launcherWindow.visibility !== Window.Minimized &&
        Qt.application.state !== Qt.ApplicationHidden && Qt.application.state !== Qt.ApplicationSuspended

    // Only the main-window indicator enables Internet probing. Focus in a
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
        return state === InternetConnectivity.Reachable ? theme.success :
               state === InternetConnectivity.NoResponse ? theme.danger :
               state === InternetConnectivity.Unavailable ? theme.warning : theme.textSecondary
    }
    readonly property color statusColor: colorForState(monitor.state)
    visible: monitor.state !== InternetConnectivity.Disabled
    hoverEnabled: true
    padding: 6
    implicitWidth: implicitContentWidth + leftPadding + rightPadding
    implicitHeight: implicitContentHeight + topPadding + bottomPadding
    Accessible.role: Accessible.Button
    Accessible.name: qsTr("%1. Show ping results").arg(monitor.statusText)
    Accessible.description: monitor.detail

    PlankTheme { id: theme }
    contentItem: RowLayout {
        spacing: 6
        PlankStatusDot {
            tone: control.statusColor
            hollow: control.monitor.state === InternetConnectivity.Checking
        }
        Label {
            objectName: "internetStatusLabel"
            text: control.monitor.statusText
            textFormat: Text.PlainText
            Layout.minimumWidth: 0
            Layout.fillWidth: true
            elide: Text.ElideRight
            color: theme.detail
            font.pixelSize: 16
            font.weight: Font.Medium
        }
    }
    ToolTip.visible: hovered
    ToolTip.delay: 500
    ToolTip.text: monitor.detail + "\n" + qsTr("Click to view live ping results.")
    onClicked: pingDialog.open()

    NavigableDialog {
        id: pingDialog
        objectName: "internetSummaryDialog"
        title: qsTr("Internet Connectivity")
        headingIcon: "qrc:/res/interface/activity.svg"
        showCloseButton: true
        modal: true
        focus: true
        padding: 20
        topPadding: 16
        bottomPadding: 8
        width: Math.max(0, Math.min(537, parent.width - 32))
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
            implicitHeight: heading ? 37 : 43
            color: heading ? theme.tableHead : index % 2 ? theme.rowAlt : theme.row

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 10
                Label {
                    objectName: row.heading ? "" : "internetSummaryAddress" + row.index
                    text: row.heading ? qsTr("Address") : row.result.address
                    textFormat: Text.PlainText
                    color: row.heading ? theme.detail : theme.textPrimary
                    font.pixelSize: 16
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    elide: Text.ElideRight
                }
                RowLayout {
                    Layout.preferredWidth: 144
                    spacing: 8
                    PlankStatusDot {
                        visible: !row.heading
                        tone: row.heading ? theme.soft : control.colorForState(row.result.state)
                        hollow: row.result?.state === InternetConnectivity.Checking
                    }
                    Label {
                        objectName: row.heading ? "" : "internetSummaryStatus" + row.index
                        text: row.heading ? qsTr("Status") : row.result.status
                        textFormat: Text.PlainText
                        color: row.heading ? theme.detail : theme.textPrimary
                        font.pixelSize: 16
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                    }
                }
                Label {
                    objectName: row.heading ? "" : "internetSummaryRtt" + row.index
                    text: row.heading ? qsTr("Round-trip time") :
                          row.rtt < 0 ? "—" : row.rtt < 1 ? qsTr("<1 ms") :
                          qsTr("%1 ms").arg(Math.round(row.rtt))
                    textFormat: Text.PlainText
                    color: row.heading ? theme.detail : theme.textPrimary
                    font.pixelSize: 16
                    horizontalAlignment: Text.AlignRight
                    Layout.preferredWidth: 142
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
                            objectName: "internetSummaryRow" + index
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
                    objectName: "internetSummaryError"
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
                objectName: "internetSummaryClose"
                text: qsTr("Close")
                primary: true
                implicitWidth: Math.max(108, contentItem.implicitWidth + leftPadding + rightPadding)
                DialogButtonBox.buttonRole: DialogButtonBox.RejectRole
                onClicked: pingDialog.close()
            }
        }
    }
}
