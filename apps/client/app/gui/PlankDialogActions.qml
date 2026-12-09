import QtQuick
import QtQuick.Controls

DialogButtonBox {
    property string note: ""
    PlankTheme { id: theme }
    alignment: Qt.AlignRight
    topPadding: 14
    bottomPadding: 14
    leftPadding: 20
    rightPadding: 20
    spacing: 8
    topInset: 0; bottomInset: 0
    background: Item {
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
