/**
 * @file src/nvenc/nvenc_bitrate.h
 * @brief Apply bitrate changes to an initialized NVENC session.
 */
#pragma once

#include "nvenc_config.h"
#include "nvenc_sdk.h"

namespace NVENC_NAMESPACE {
  /** @brief Keep the initialized settings needed to change CBR on the live encoder. */
  struct bitrate_config {
    NV_ENC_INITIALIZE_PARAMS init {};  ///< Initialization settings with no borrowed configuration pointer.
    NV_ENC_CONFIG config {};  ///< Last configuration accepted by the driver.
    std::uint32_t vbv_fps {};  ///< Rate used to size custom VBV. Zero preserves the driver's preset.
    int vbv_increase {};  ///< Configured headroom above one frame, in percent.
    bool dynamic {};  ///< Driver advertises live bitrate changes for the selected codec.

    /** @brief Apply the same target and VBV calculation at startup and between frames. */
    void set_target(NV_ENC_RC_PARAMS &rc, std::uint32_t kbps) const {
      rc.averageBitRate = kbps * 1000;
      if (vbv_fps) {
        rc.vbvBufferSize = ::nvenc::vbv_buffer_bits(rc.averageBitRate / vbv_fps, vbv_increase);
      }
    }

    /** @brief Change only the rate fields and retain the previous configuration on failure. */
    NVENCSTATUS reconfigure(void *encoder, const NV_ENCODE_API_FUNCTION_LIST &api, std::uint32_t kbps) {
      if (config.rcParams.averageBitRate == kbps * 1000) {
        return NV_ENC_SUCCESS;
      }
      if (!dynamic || !api.nvEncReconfigureEncoder) {
        return NV_ENC_ERR_UNSUPPORTED_PARAM;
      }

      auto next = config;
      set_target(next.rcParams, kbps);
      NV_ENC_RECONFIGURE_PARAMS change {};
      change.version = NV_ENC_RECONFIGURE_PARAMS_VER;
      change.reInitEncodeParams = init;
      change.reInitEncodeParams.encodeConfig = &next;
      // Keep reference pictures and rate-control history across the change.
      const auto status = api.nvEncReconfigureEncoder(encoder, &change);
      if (status == NV_ENC_SUCCESS) {
        config.rcParams = next.rcParams;
      }
      return status;
    }
  };
}  // namespace NVENC_NAMESPACE
