#include "src/nvenc/nvenc_config.h"

#include <cstdlib>
#include <iostream>

namespace {
  using mode = nvenc::nvenc_two_pass;

  constexpr bool selects(std::string_view value, mode expected_hevc, mode expected_h264) {
    const auto parsed = nvenc::parse_two_pass(value);
    if (!parsed) {
      return false;
    }
    nvenc::nvenc_config config;
    config.two_pass = *parsed;
    return config.two_pass_for_codec(true) == expected_hevc &&
           config.two_pass_for_codec(false) == expected_h264;
  }

  static_assert(nvenc::nvenc_config {}.two_pass == mode::automatic);
  static_assert(selects("auto", mode::disabled, mode::quarter_resolution));
  static_assert(selects("disabled", mode::disabled, mode::disabled));
  static_assert(selects("quarter_res", mode::quarter_resolution, mode::quarter_resolution));
  static_assert(selects("full_res", mode::full_resolution, mode::full_resolution));
  static_assert(!nvenc::parse_two_pass("unknown"));
  static_assert(!nvenc::parse_two_pass(""));
}

int main(int argc, char **argv) {
  if (argc != 2 || !selects(argv[1], mode::disabled, mode::quarter_resolution)) {
    std::cerr << "Packaged Host multipass setting must select single-pass HEVC and quarter-resolution H.264\n";
    return EXIT_FAILURE;
  }
  std::cout << "nvenc_codec_multipass=pass\n";
}
