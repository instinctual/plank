import QtQuick
import QtQuick.Controls

DialogButtonBox {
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
    }
    delegate: PlankButton {
        primary: DialogButtonBox.buttonRole === DialogButtonBox.AcceptRole ||
                 DialogButtonBox.buttonRole === DialogButtonBox.YesRole
    }
}
