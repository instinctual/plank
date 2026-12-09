import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

// Add/Edit share stable bookmark values, independent of filtered row indices.
Control {
    id: control
    property int captureSource: 0
    property int hostDisplayPolicy: -1
    readonly property int layoutChoice: currentIndex >= 0 && currentIndex < choices.count ?
                                           choices.get(currentIndex).val : 0
    property bool rebuilding: false
    property int selectedChoice: 0
    property int currentIndex: -1
    readonly property int count: choices.count
    readonly property string currentText: currentIndex >= 0 && currentIndex < count ? choices.get(currentIndex).text : ""
    ListModel { id: choices }
    PlankTheme { id: theme }
    padding: 0
    background: null
    contentItem: GridLayout {
        columns: control.availableWidth < 470 ? 2 : Math.max(1, choices.count)
        rowSpacing: 6; columnSpacing: 6
        Repeater {
            model: choices
            delegate: RadioButton {
                id: choice
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                implicitHeight: 57
                autoExclusive: false
                text: model.text
                checked: control.currentIndex === index
                onClicked: control.currentIndex = index
                indicator: Rectangle {
                    x: choice.width - width - 10; y: 10
                    width: 10; height: 10; radius: 5
                    color: "transparent"; border.color: choice.checked ? theme.accent : theme.textSecondary
                    Rectangle { anchors.centerIn: parent; width: 4; height: 4; radius: 2; color: theme.accent; visible: choice.checked }
                }
                contentItem: Column {
                    spacing: 4
                    Image {
                        source: "qrc:/res/interface/" + (model.val === 3 ? "columns-2" : model.val === 0 ? "laptop" : "monitor") + ".svg"
                        width: 15; height: 15
                    }
                    Text {
                        width: parent.width; text: model.val === 3 ? qsTr("Two virtual displays") : choice.text; font.pixelSize: 12
                        color: theme.textPrimary; elide: Text.ElideRight
                    }
                }
                padding: 9
                background: Rectangle {
                    radius: theme.radiusMedium
                    color: choice.checked ? theme.accentSoft : choice.hovered ? theme.surfaceHover : theme.field
                    border.color: choice.checked || choice.visualFocus ? theme.accent : theme.border
                }
                ToolTip.text: text
                ToolTip.visible: hovered && contentItem.children[1].truncated
            }
        }
    }

    function selectLayout(choice) {
        selectedChoice = choice
        rebuild()
    }

    function rebuild() {
        rebuilding = true
        var desired = selectedChoice
        choices.clear()
        if (captureSource === 2) {
            choices.append({text: qsTr("Match client display(s)"), val: 0})
            choices.append({text: qsTr("One Mac virtual display"), val: 1})
        } else {
            choices.append({text: qsTr("Match client displays"), val: 0})
            if (hostDisplayPolicy !== 0) {
                choices.append({text: qsTr("Match Host"), val: 1})
            }
            choices.append({text: qsTr("One virtual display"), val: 2})
            choices.append({text: qsTr("Two virtual displays (horizontal)"), val: 3})
        }
        var selection = 0
        for (var i = 0; i < choices.count; ++i) {
            if (choices.get(i).val === desired) selection = i
        }
        currentIndex = selection
        selectedChoice = choices.get(selection).val
        rebuilding = false
    }

    onCurrentIndexChanged: {
        if (!rebuilding && currentIndex >= 0 && currentIndex < choices.count)
            selectedChoice = choices.get(currentIndex).val
    }
    onCaptureSourceChanged: selectLayout(0)
    onHostDisplayPolicyChanged: rebuild()
    Component.onCompleted: rebuild()
}
