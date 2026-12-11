import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.2

Label {
    PlankTheme {
        id: theme
    }

    Layout.preferredWidth: Math.min(290, parent.width * 0.46)
    Layout.minimumWidth: 0
    Layout.alignment: Qt.AlignVCenter
    color: theme.textPrimary
    font.pixelSize: 14
    wrapMode: Text.Wrap
}
