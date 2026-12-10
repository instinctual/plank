import QtQuick
import QtQuick.Controls

PlankComboBox {
    required property bool macHost
    currentIndex: 0
    model: [qsTr("Native (1:1 pixels)"), qsTr("Scaled-Span")]
    Accessible.name: qsTr("Scaling")
    Accessible.description: macHost
        ? qsTr("Mac Hosts stream the prepared desktop resolution. The Client fits it to the window.")
        : qsTr("Native sends the Host's original pixels. Scaled-Span fits the stream to the selected Client screens. Both fit the picture to the window.")
    ToolTip.text: Accessible.description
    ToolTip.visible: hovered || visualFocus
    ToolTip.delay: 600
}
