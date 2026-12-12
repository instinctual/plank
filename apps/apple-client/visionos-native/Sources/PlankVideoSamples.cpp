// SPDX-License-Identifier: GPL-3.0-or-later
#include "../../shared/Bridge/PlankVideoSamples.h"
#include "plank_encoding_profiles.h"
#include "ffmpeg-testframes.h"
// Only the chart bytes are shared. VideoToolbox needs no trailing padding.
#define AV_INPUT_BUFFER_PADDING_SIZE 0
#include "applevideo-test-frame.h"
#undef AV_INPUT_BUFFER_PADDING_SIZE

const uint8_t *plank_vision_video_sample(const char *capture, const char *mode,
                                         int format, size_t *length) {
    using namespace PlankDecoderTestFrames;
    if (!length) return nullptr;
    *length = 0;
    if (!capture || !mode) return nullptr;
    const auto *profile = plank_encoding_profile_named(mode, strlen(mode));
    if (!profile || profile->video_format != format) return nullptr;
    int source = 0;
    while (source < PLANK_SOURCE_COUNT && strcmp(capture, plank_capture_name(source))) ++source;
    if (source == PLANK_SOURCE_COUNT || !plank_encoding_supports_capture(profile, source)) return nullptr;
    switch (profile->id) {
    case PLANK_ENCODING_NVENC_H264_8_444:
        *length = sizeof(k_h264High_444TestFrame);
        return k_h264High_444TestFrame;
    case PLANK_ENCODING_NVENC_HEVC_8_444:
        *length = sizeof(k_HEVCRExt8_444IdentityGbrTestFrame);
        return k_HEVCRExt8_444IdentityGbrTestFrame;
    case PLANK_ENCODING_NVENC_HEVC_10_444:
        *length = sizeof(k_HEVCRExt10_444IdentityGbrTestFrame);
        return k_HEVCRExt10_444IdentityGbrTestFrame;
    case PLANK_ENCODING_APPLE_HEVC_10_420:
        *length = k_AppleHEVCMain10TestFrameSize;
        return k_AppleHEVCMain10TestFrame;
    case PLANK_ENCODING_APPLE_HEVC_10_444:
        *length = k_AppleHEVCRext10TestFrameSize;
        return k_AppleHEVCRext10TestFrame;
    default: return nullptr;
    }
}
