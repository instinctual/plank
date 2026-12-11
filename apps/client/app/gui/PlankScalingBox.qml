import QtQuick
import QtQuick.Controls

PlankComboBox {
    required property bool macHost
    currentIndex: 0
    model: [qsTr("Native (1:1 pixels)"), qsTr("Scaled-Span")]
    Accessible.name: qsTr("Scaling")
    Accessible.description: macHost
        ? qsTr("Mac Hosts stream the prepared desktop resolution.\nThe Client fits it to the window.")
        : qsTr("Native sends the original Host resolution.\nScaled-Span can reduce it to fit the selected screens.\nBoth fit the picture to the window.")
    ToolTip.text: Accessible.description
    ToolTip.visible: (hovered || visualFocus) && !down
    ToolTip.delay: 600
}
