import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Label {
    id: label
    PlankTheme { id: theme }

    Layout.fillWidth: true
    Layout.fillHeight: true
    Layout.preferredWidth: 1
    Layout.minimumWidth: 0
    Layout.minimumHeight: 61
    topPadding: 9
    bottomPadding: 9
    verticalAlignment: Text.AlignVCenter
    color: theme.textPrimary
    font.pixelSize: 17
    wrapMode: Text.Wrap
    Rectangle {
        anchors.bottom: parent.bottom
        x: -label.x
        width: label.parent.width
        height: 1
        color: theme.hairline
    }
}
