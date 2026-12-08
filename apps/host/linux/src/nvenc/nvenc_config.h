/**
 * @file src/nvenc/nvenc_config.h
 * @brief Declarations for NVENC encoder configuration.
 */
#pragma once

#include <cstdint>
#include <optional>
#include <string_view>

namespace nvenc {

  /**
   * @brief Enumerates supported NVENC multipass policies.
   */
  enum class nvenc_two_pass {
    disabled,  ///< Encode the frame in a single pass.
    quarter_resolution,  ///< Analyze the frame at quarter resolution before encoding it.
    full_resolution,  ///< Analyze the frame at full resolution before encoding it.
    automatic,  ///< Select the Host default for the negotiated codec.
  };

  /**
   * @brief Read an administrator's NVENC multipass setting.
   * @param value The value of nvenc_twopass.
   * @return The requested policy, or an empty value for an unrecognized setting.
   */
  constexpr std::optional<nvenc_two_pass> parse_two_pass(std::string_view value) {
    if (value == "auto") {
      return nvenc_two_pass::automatic;
    }
    if (value == "disabled") {
      return nvenc_two_pass::disabled;
    }
    if (value == "quarter_res") {
      return nvenc_two_pass::quarter_resolution;
    }
    if (value == "full_res") {
      return nvenc_two_pass::full_resolution;
    }
    return std::nullopt;
  }

  /**
   * @brief Enumerates supported nVENC split frame encoding options.
   */
  enum class nvenc_split_frame_encoding {
    disabled,  ///< Disable
    driver_decides,  ///< Let driver decide
    force_enabled,  ///< Force-enable
  };

  /**
   * @brief NVENC encoder configuration.
   */
  struct nvenc_config {
    // Quality preset from 1 to 7, higher is slower
    int quality_preset = 1;  ///< Quality preset.

    nvenc_two_pass two_pass = nvenc_two_pass::automatic;  ///< Multipass policy from the Host configuration.

    /**
     * @brief Resolve the configured multipass policy for an encoder session.
     * @param hevc Whether the session uses HEVC.
     * @return The concrete multipass setting for the driver.
     */
    constexpr nvenc_two_pass two_pass_for_codec(bool hevc) const {
      if (two_pass == nvenc_two_pass::automatic) {
        return hevc ? nvenc_two_pass::disabled : nvenc_two_pass::quarter_resolution;
      }
      return two_pass;
    }

    int vbv_percentage_increase = 250;  ///< Percentage added to one average frame of VBV capacity.

    /**
     * @brief Calculate the NVENC VBV capacity at the negotiated bitrate and frame rate.
     * @param bits_per_frame Target bits per frame, derived from the validated session parameters.
     * @return Buffer capacity in bits for the configured 0–400 percent increase.
     */
    constexpr std::uint32_t vbv_buffer_bits(std::uint32_t bits_per_frame) const {
      return static_cast<std::uint32_t>(std::uint64_t {bits_per_frame} * (100 + vbv_percentage_increase) / 100);
    }

    // Improves fades compression, uses CUDA cores
    bool weighted_prediction = false;  ///< Enable weighted prediction for NVENC.

    // Allocate more bitrate to flat regions since they're visually more perceptible, uses CUDA cores
    bool adaptive_quantization = false;  ///< Enable adaptive quantization for NVENC.

    // Don't use QP below certain value, limits peak image quality to save bitrate
    bool enable_min_qp = false;  ///< Enable minimum QP limits for NVENC.

    // Min QP value for H.264 when enable_min_qp is selected
    unsigned min_qp_h264 = 19;  ///< Min qp h264.

    // Min QP value for HEVC when enable_min_qp is selected
    unsigned min_qp_hevc = 23;  ///< Min qp HEVC.

    // Use CAVLC entropy coding in H.264 instead of CABAC, not relevant and here for historical reasons
    bool h264_cavlc = false;  ///< Use CAVLC entropy coding for H.264.

    // Add filler data to encoded frames to stay at target bitrate, mainly for testing
    bool insert_filler_data = false;  ///< Insert filler data to maintain bitrate constraints.

    // Enable split-frame encoding if the gpu has multiple NVENC hardware clusters
    nvenc_split_frame_encoding split_frame_encoding = nvenc_split_frame_encoding::driver_decides;  ///< Split frame encoding.
  };

}  // namespace nvenc
