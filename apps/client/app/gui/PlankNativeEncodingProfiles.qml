import QtQuick 2.15
import StreamingPreferences 1.0

// Selecting Native X11 in either bookmark dialog selects the first profile.
ListModel {
    ListElement {
        text: qsTr("H.265 10-bit 4:4:4 (identity GBR) — NVENC")
        val: StreamingPreferences.PLANK_PROFILE_NVENC_HEVC_10BIT_444
    }
    ListElement {
        text: qsTr("H.264 10-bit 4:4:4 (identity GBR) — x264")
        val: StreamingPreferences.PLANK_PROFILE_H264_10BIT_444
    }
}
