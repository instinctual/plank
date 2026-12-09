import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: scroll
    default property alias fields: column.data
    clip: true
    contentWidth: availableWidth
    contentHeight: column.implicitHeight
    implicitHeight: contentHeight + topPadding + bottomPadding

    contentData: [
        ColumnLayout {
            id: column
            spacing: 7
            width: scroll.availableWidth
        }
    ]
}
