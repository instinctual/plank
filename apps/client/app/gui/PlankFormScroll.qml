import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ScrollView {
    id: scroll
    default property alias fields: column.data
    property alias fieldSpacing: column.spacing
    implicitWidth: column.implicitWidth + leftPadding + rightPadding
    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
    clip: true
    contentWidth: availableWidth
    contentHeight: column.implicitHeight
    implicitHeight: contentHeight + topPadding + bottomPadding

    function measureFields() {
        column.ensurePolished()
    }

    contentData: [
        ColumnLayout {
            id: column
            spacing: 7
            width: scroll.availableWidth
        }
    ]
}
