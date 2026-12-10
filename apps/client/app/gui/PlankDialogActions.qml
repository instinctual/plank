import QtQuick
import QtQuick.Controls

DialogButtonBox {
    alignment: Qt.AlignRight
    topPadding: 14
    bottomPadding: 14
    leftPadding: 20
    rightPadding: 20
    spacing: 8
    topInset: 0; bottomInset: 0
    background: null
    delegate: PlankButton {
        primary: DialogButtonBox.buttonRole === DialogButtonBox.AcceptRole ||
                 DialogButtonBox.buttonRole === DialogButtonBox.YesRole
    }
}
