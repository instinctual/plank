/**
 * @file src/nvenc/profile_probe.h
 * @brief Select only the Linux NVENC profiles PLANK can negotiate.
 */
#pragma once

#include <bitset>
#include <plank_encoding_profiles.h>

namespace nvenc {
  using supported_profiles = std::bitset<PLANK_ENCODING_COUNT>;  ///< Qualified PLANK bookmark profile IDs.

  /**
   * @brief Test each eligible profile independently, starting with no previous successes.
   * @param capture PLANK capture source for this display.
   * @param encode Callback that validates a real encoded picture for this profile.
   * @return Only profiles that produced a usable picture on this display.
   */
  template<class Encode>
  supported_profiles probe_profiles(PlankCapture capture, Encode encode) {
    supported_profiles supported;
    for (const auto &profile : plank_encoding_profiles) {
      if (profile.encoder != PLANK_ENCODER_NVENC || !profile.rgb_identity ||
          !plank_encoding_supports_capture(&profile, capture)) {
        continue;
      }
      switch (profile.video_format) {
        case VIDEO_FORMAT_H264_HIGH8_444:
        case VIDEO_FORMAT_H265_REXT8_444:
        case VIDEO_FORMAT_H265_REXT10_444:
          supported.set(profile.id, encode(profile));
          break;
      }
    }
    return supported;
  }
}  // namespace nvenc
