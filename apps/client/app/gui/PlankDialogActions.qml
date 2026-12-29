import QtQuick
import QtQuick.Controls

DialogButtonBox {
    id: actions
    PlankTheme { id: theme }
    alignment: Qt.AlignRight
    topPadding: 16
    bottomPadding: 16
    leftPadding: 22
    rightPadding: 22
    spacing: 10
    topInset: 0
    bottomInset: 0
    background: Item {
        Rectangle { width: parent.width; height: 1; color: theme.outline }
    }
    delegate: PlankButton {
        primary: DialogButtonBox.buttonRole === DialogButtonBox.AcceptRole ||
                 DialogButtonBox.buttonRole === DialogButtonBox.YesRole ||
                 actions.standardButtons === Dialog.Close
        flat: !primary && actions.count > 1
        implicitWidth: Math.max(primary ? 124 : 100, contentItem.implicitWidth + leftPadding + rightPadding)
    }
}
