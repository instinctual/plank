/**
 * @file src/cbs.cpp
 * @brief Inspect the color metadata in an encoded NVENC probe frame.
 */
extern "C" {
#include <libavcodec/avcodec.h>
#include <libavcodec/cbs_h264.h>
#include <libavcodec/cbs_h265.h>
}
#include "cbs.h"
#include "utility.h"

namespace cbs {
  bool validate_sps(const std::uint8_t *data, std::size_t size, int codec_id) {
    CodedBitstreamContext *ctx = nullptr;
    if (ff_cbs_init(&ctx, static_cast<AVCodecID>(codec_id), nullptr) < 0) {
      return false;
    }
    CodedBitstreamFragment fragment {};
    auto cleanup = util::fail_guard([&] {
      ff_cbs_fragment_free(&fragment);
      ff_cbs_close(&ctx);
    });
    if (ff_cbs_read(ctx, &fragment, nullptr, data, size) < 0) {
      return false;
    }
    if (codec_id == AV_CODEC_ID_H264) {
      const auto *sps = static_cast<CodedBitstreamH264Context *>(ctx->priv_data)->active_sps;
      return sps && sps->vui_parameters_present_flag;
    }
    const auto *sps = static_cast<CodedBitstreamH265Context *>(ctx->priv_data)->active_sps;
    return sps && sps->vui_parameters_present_flag;
  }
}  // namespace cbs
