import QtQuick

Rectangle {
    required property color tone
    property bool hollow: false
    implicitWidth: 9
    implicitHeight: 9
    radius: width / 2
    color: hollow ? "transparent" : tone
    border.width: hollow ? 1 : 0
    border.color: tone
    Accessible.ignored: true
}
