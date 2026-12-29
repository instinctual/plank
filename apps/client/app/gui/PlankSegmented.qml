import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Control {
    id: control
    required property var model
    property int currentIndex: 0
    readonly property string currentText: model && currentIndex >= 0 ? model[currentIndex] || "" : ""
    signal activated(int index)
    padding: 2
    implicitHeight: 39
    PlankTheme { id: theme }
    background: Rectangle { color: theme.inset; radius: theme.radiusSmall }
    contentItem: RowLayout {
        spacing: 0
        Repeater {
            model: control.model
            delegate: Button {
                id: segment
                required property int index
                required property string modelData
                readonly property bool chosen: control.currentIndex === index
                text: modelData
                Accessible.role: Accessible.RadioButton
                Accessible.checked: chosen
                Layout.fillWidth: true; Layout.fillHeight: true
                Layout.minimumWidth: 0
                implicitWidth: implicitContentWidth + leftPadding + rightPadding
                topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                leftPadding: 10; rightPadding: 10; topPadding: 0; bottomPadding: 0
                onClicked: control.activated(index)
                ToolTip.text: text
                ToolTip.visible: contentItem.truncated && (hovered || visualFocus)
                contentItem: Text {
                    text: segment.text
                    color: !segment.enabled ? theme.textDisabled : segment.chosen ? theme.selectedText : theme.detail
                    font.pixelSize: 15
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                background: Rectangle {
                    color: segment.chosen ? theme.selected : segment.hovered ? theme.surfaceHover : "transparent"
                    border.width: segment.visualFocus ? 2 : segment.chosen ? 1 : 0
                    border.color: segment.visualFocus ? theme.accent : theme.focus
                    radius: 3
                }
            }
        }
    }
}
