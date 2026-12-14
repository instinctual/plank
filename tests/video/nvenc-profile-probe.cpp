/** @file Exercise the product catalog against every combination of encoder failures. */
#include "src/nvenc/profile_probe.h"
#include <array>
#include <cassert>
#include <cstring>
#include <iostream>

int main() {
  constexpr std::array<int, 3> ids {
    PLANK_ENCODING_NVENC_H264_8_444, PLANK_ENCODING_NVENC_HEVC_8_444, PLANK_ENCODING_NVENC_HEVC_10_444
  };
  for (auto capture : {PLANK_SOURCE_NVFBC, PLANK_SOURCE_X11, PLANK_SOURCE_SCK}) {
    for (unsigned available = 0; available < 8; ++available) {
      nvenc::supported_profiles attempted, expected, accepted;
      for (unsigned i = 0; i < ids.size(); ++i) {
        if (capture == PLANK_SOURCE_NVFBC || (capture == PLANK_SOURCE_X11 && i == 2)) {
          expected.set(ids[i]);
          accepted.set(ids[i], (available & (1U << i)) != 0);
        }
      }
      const auto result = nvenc::probe_profiles(capture, [&](const PlankEncodingProfile &profile) {
        assert(profile.encoder == PLANK_ENCODER_NVENC && profile.rgb_identity);
        assert(!std::strcmp(profile.chroma, "4:4:4"));
        assert(!attempted[profile.id]);
        attempted.set(profile.id);
        return accepted[profile.id];
      });
      assert(attempted == expected && result == accepted);
    }
  }
  std::cout << "NVENC: independent profile probes, source eligibility and failure combinations passed\n";
}
