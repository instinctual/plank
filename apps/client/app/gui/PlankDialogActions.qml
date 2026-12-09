import QtQuick
import QtQuick.Controls

DialogButtonBox {
    property string note: ""
    PlankTheme { id: theme }
    alignment: Qt.AlignRight
    padding: 12
    rightPadding: 20
    topInset: 0; bottomInset: 0
    background: Rectangle {
        color: theme.chrome
        radius: theme.radiusLarge
        Rectangle { width: parent.width; height: theme.radiusLarge; color: theme.chrome }
        Rectangle { width: parent.width; height: 1; color: theme.borderSubtle }
        Label {
            anchors.left: parent.left; anchors.leftMargin: 20; anchors.verticalCenter: parent.verticalCenter
            visible: !!text && parent.width >= 440
            text: note; font.pixelSize: 11; color: theme.textSecondary
        }
    }
    delegate: PlankButton {
        primary: DialogButtonBox.buttonRole === DialogButtonBox.AcceptRole ||
                 DialogButtonBox.buttonRole === DialogButtonBox.YesRole
    }
}
