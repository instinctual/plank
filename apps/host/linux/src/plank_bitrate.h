/**
 * @file src/plank_bitrate.h
 * @brief Validation for PLANK active-session bitrate messages.
 */
#pragma once

#include <algorithm>
#include <cstdint>
#include <optional>

namespace plank::bitrate {
  constexpr int minimum_kbps = 500;
  constexpr int maximum_kbps = 500000;

  /** @brief Result returned by the encoder to the control thread for a specific request. */
  struct applied_target {
    int requested_kbps;  ///< Target sent by the Client.
    int applied_kbps;  ///< Target retained by the running encoder.
  };

  /** @brief Negotiated QUIC scheduling rates in kilobits per second. */
  struct transport_rate {
    int target_kbps;  ///< Base transport rate.
    int peak_kbps;  ///< Transport rate with administrator-configured headroom.
  };

  /** @brief Map a validated encoder target into the supported QUIC scheduling range. */
  constexpr transport_rate transport_for(int encoder_kbps, int peak_percentage) {
    const int target = std::max(encoder_kbps, 10000);
    return {target, std::clamp(encoder_kbps * peak_percentage / 100, target, 1000000)};
  }

  /**
   * @brief Validate an encoder target supplied during native setup or by the control stream.
   */
  inline std::optional<int> validate_target(const std::int64_t bitrate_kbps) {
    if (bitrate_kbps < minimum_kbps || bitrate_kbps > maximum_kbps) {
      return std::nullopt;
    }
    return static_cast<int>(bitrate_kbps);
  }

}  // namespace plank::bitrate
