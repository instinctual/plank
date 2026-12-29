import QtQuick
import QtQuick.Controls

SpinBox {
    id: control
    property string unit: ""
    readonly property int buttonSize: unit ? 28 : 38
    PlankTheme { id: theme }

    implicitHeight: 39
    implicitWidth: unit ? Math.max(136, leftPadding + rightPadding + 58) : 150
    leftPadding: enabled ? buttonSize : 12
    rightPadding: leftPadding + (unit ? suffix.implicitWidth + 5 : 0)
    topPadding: 0
    bottomPadding: 0
    font.pixelSize: unit ? 16 : 18
    editable: true

    contentItem: TextInput {
        text: control.displayText
        font: control.font
        color: control.enabled ? theme.textPrimary : theme.soft
        selectionColor: theme.action
        selectedTextColor: theme.accentText
        horizontalAlignment: control.unit ? Text.AlignRight : Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        readOnly: !control.editable
        selectByMouse: true
        validator: control.validator
        inputMethodHints: control.inputMethodHints
        clip: true
    }
    Label {
        id: suffix
        visible: !!control.unit
        x: control.width - control.leftPadding - width
        anchors.verticalCenter: parent.verticalCenter
        text: control.unit
        color: control.enabled ? theme.textPrimary : theme.soft
        font: control.font
    }

    component StepButton: Rectangle {
        id: button
        required property bool increment
        readonly property bool down: increment ? control.up.pressed : control.down.pressed
        readonly property bool hovered: increment ? control.up.hovered : control.down.hovered
        visible: control.enabled
        implicitWidth: control.buttonSize
        implicitHeight: control.height - 2
        x: increment !== control.mirrored ? control.width - width - 1 : 1
        y: 1
        radius: theme.radiusSmall
        color: down ? theme.surfacePressed : hovered ? theme.surfaceHover : "transparent"
        Rectangle {
            anchors.centerIn: parent
            width: 14; height: 2; radius: 1
            color: button.enabled ? theme.detail : theme.textDisabled
        }
        Rectangle {
            visible: button.increment
            anchors.centerIn: parent
            width: 2; height: 14; radius: 1
            color: button.enabled ? theme.detail : theme.textDisabled
        }
    }
    up.indicator: StepButton { increment: true }
    down.indicator: StepButton { increment: false }
    background: Rectangle {
        radius: theme.radiusSmall
        color: control.enabled ? theme.field : theme.rowAlt
        border.color: control.activeFocus ? theme.focus : control.enabled ? theme.border : theme.outline
    }
}
