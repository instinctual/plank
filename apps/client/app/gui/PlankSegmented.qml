import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Control {
    id: control
    required property var model
    property int currentIndex: 0
    readonly property string currentText: model && currentIndex >= 0 ? model[currentIndex] || "" : ""
    signal activated(int index)
    padding: 3
    implicitHeight: 34
    PlankTheme { id: theme }
    background: Rectangle { color: theme.field; radius: 6; border.color: theme.border }
    contentItem: RowLayout {
        spacing: 2
        Repeater {
            model: control.model
            delegate: Button {
                id: segment
                required property int index
                required property string modelData
                text: modelData
                Accessible.role: Accessible.RadioButton
                Accessible.checked: control.currentIndex === index
                Layout.fillWidth: true; Layout.fillHeight: true
                topInset: 0; bottomInset: 0; leftInset: 0; rightInset: 0
                leftPadding: 7; rightPadding: 7; topPadding: 0; bottomPadding: 0
                onClicked: control.activated(index)
                contentItem: Text { text: segment.text; color: control.currentIndex === segment.index ? theme.textPrimary : theme.textSecondary; font.pixelSize: 12; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
                background: Rectangle {
                    color: control.currentIndex === segment.index ? theme.surfaceHover : segment.hovered ? theme.surfaceRaised : "transparent"
                    border.width: segment.visualFocus ? 1 : 0; border.color: theme.accent; radius: 4
                }
            }
        }
    }
}
