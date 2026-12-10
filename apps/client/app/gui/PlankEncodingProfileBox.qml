import QtQuick 2.15
import QtQuick.Controls 2.15
import StreamingPreferences 1.0

PlankComboBox {
    property int captureSource: StreamingPreferences.PLANK_CAPTURE_NVFBC_8BIT
    textRole: "text"
    valueRole: "val"
    fixedValue: count <= 1
    Accessible.name: qsTr("Encoding profile")
    Accessible.description: currentText
    ToolTip.text: currentText
    ToolTip.visible: contentItem?.truncated === true && (hovered || visualFocus) && !down
    ToolTip.delay: 600
    model: captureSource === StreamingPreferences.PLANK_CAPTURE_X11_NATIVE10 ? nativeProfiles :
           captureSource === StreamingPreferences.PLANK_CAPTURE_SCREENCAPTUREKIT ? appleProfiles : nvfbcProfiles

    onModelChanged: currentIndex = 0

    function selectProfile(profile) {
        currentIndex = Math.max(0, indexOfValue(profile))
    }

    ListModel {
        id: nvfbcProfiles
        ListElement {
            text: qsTr("H.265 10-bit 4:4:4 (identity GBR) — NVENC")
            val: StreamingPreferences.PLANK_PROFILE_NVENC_HEVC_10BIT_444
        }
        ListElement {
            text: qsTr("H.264 8-bit 4:4:4 (identity GBR) — NVENC")
            val: StreamingPreferences.PLANK_PROFILE_NVENC_H264_8BIT_444
        }
        ListElement {
            text: qsTr("H.265 8-bit 4:4:4 (identity GBR) — NVENC")
            val: StreamingPreferences.PLANK_PROFILE_NVENC_HEVC_8BIT_444
        }
    }
    ListModel {
        id: nativeProfiles
        ListElement {
            text: qsTr("H.265 10-bit 4:4:4 (identity GBR) — NVENC")
            val: StreamingPreferences.PLANK_PROFILE_NVENC_HEVC_10BIT_444
        }
    }
    ListModel {
        id: appleProfiles
        ListElement {
            text: qsTr("HEVC 10-bit 4:2:0 — Apple VideoToolbox")
            val: StreamingPreferences.PLANK_PROFILE_APPLE_HEVC_10BIT_420
        }
        ListElement {
            text: qsTr("HEVC 10-bit 4:4:4 — Apple VideoToolbox")
            val: StreamingPreferences.PLANK_PROFILE_APPLE_HEVC_10BIT_444
        }
    }
}
