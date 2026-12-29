import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Control {
    id: control
    property int captureSource: 0
    property int hostDisplayPolicy: -1
    // Use the editor's available width so the tiles open in the correct number of columns.
    property real formWidth: availableWidth
    readonly property bool macHost: captureSource === 2
    readonly property bool matchHostUnavailable: !macHost && hostDisplayPolicy === 0
    readonly property string unavailableReason: qsTr("This Host is configured for virtual displays.")
    // Indices are the stored layout IDs for each Host platform.
    readonly property var labels: macHost
        ? [qsTr("Match client display(s)"), qsTr("One Mac virtual display")]
        : [qsTr("Match client displays"), qsTr("Match Host"), qsTr("One virtual display"),
           qsTr("Two virtual displays (horizontal)")]
    property int layoutChoice: 0

    function selectLayout(value) {
        layoutChoice = value >= 0 && value < labels.length && !(value === 1 && matchHostUnavailable) ? value : 0
    }
    onMatchHostUnavailableChanged: if (matchHostUnavailable && layoutChoice === 1) selectLayout(0)
    // Linux capture sources share layout IDs. A different Host platform has its own choices.
    onMacHostChanged: selectLayout(0)

    PlankTheme { id: theme }
    padding: 0
    background: null
    contentItem: GridLayout {
        columns: control.formWidth < 340 ? 1 : control.formWidth < 645 ? 2 : control.labels.length
        rowSpacing: 7; columnSpacing: 7
        Repeater {
            model: control.labels.length
            delegate: Item {
                id: tile
                required property int index
                readonly property bool unavailable: index === 1 && control.matchHostUnavailable
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 64
                RadioButton {
                    id: choice
                    objectName: "hostLayoutChoice" + tile.index
                    anchors.fill: parent
                    enabled: !tile.unavailable
                    autoExclusive: false
                    text: control.labels[tile.index]
                    checked: control.layoutChoice === tile.index
                    Accessible.description: tile.unavailable ? control.unavailableReason : ""
                    onClicked: control.selectLayout(tile.index)
                    indicator: Rectangle {
                        x: choice.width - width - 12; y: 11
                        width: 13; height: 13; radius: 7
                        color: "transparent"
                        border.color: choice.checked ? theme.focus : tile.unavailable ? theme.outline : theme.soft
                        Rectangle { anchors.centerIn: parent; width: 7; height: 7; radius: 4; color: theme.accent; visible: choice.checked }
                    }
                    contentItem: Column {
                        spacing: 5
                        Image {
                            source: "qrc:/res/interface/" + (tile.unavailable ? "monitor-off" :
                                tile.index === 3 ? "columns-2" : tile.index === 0 ? "laptop" : "monitor") + ".svg"
                            width: 20; height: 20
                            sourceSize: Qt.size(40, 40)
                        }
                        Text {
                            id: label
                            width: parent.width; text: tile.index === 3 ? qsTr("Two virtual displays") : choice.text
                            font.pixelSize: 15; color: tile.unavailable ? theme.textDisabled : theme.textPrimary
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 13
                            elide: Text.ElideRight
                        }
                    }
                    padding: 10
                    topPadding: 9
                    background: Rectangle {
                        radius: theme.radiusSmall
                        color: tile.unavailable ? theme.row : choice.checked ? theme.selected :
                               choice.hovered ? theme.surfaceHover : theme.inset
                        border.width: choice.visualFocus ? 2 : 1
                        border.color: choice.visualFocus ? theme.accent : choice.checked ? theme.focus : theme.outline
                    }
                }
                // Keep the explanation hoverable when the radio button is disabled.
                HoverHandler { id: hover }
                ToolTip.text: tile.unavailable ? control.unavailableReason : choice.text
                ToolTip.visible: (hover.hovered || choice.visualFocus) && (tile.unavailable || label.truncated)
            }
        }
    }
}
