#include "src/nvenc/nvenc_bitrate.h"

#include <cassert>
#include <cstring>
#include <iostream>

namespace {
  using namespace NVENC_NAMESPACE;

  struct driver {
    const bitrate_config &active;
    unsigned calls = 0;
    unsigned kbps = 0;
    NVENCSTATUS result = NV_ENC_SUCCESS;
  };

  NVENCSTATUS NVENCAPI reconfigure(void *encoder, NV_ENC_RECONFIGURE_PARAMS *change) {
    auto &d = *static_cast<driver *>(encoder);
    ++d.calls;
    assert(change->version == NV_ENC_RECONFIGURE_PARAMS_VER);
    assert(!change->resetEncoder && !change->forceIDR);
    const auto &init = change->reInitEncodeParams;
    assert(init.version == NV_ENC_INITIALIZE_PARAMS_VER && init.enablePTD);
    assert(std::memcmp(&init.encodeGUID, &d.active.init.encodeGUID, sizeof(GUID)) == 0);
    assert(init.encodeWidth == d.active.init.encodeWidth && init.frameRateNum == 60000 && init.frameRateDen == 1001);
    assert(init.encodeConfig != &d.active.config);
    auto expected = d.active.config;
    expected.rcParams.averageBitRate = d.kbps * 1000;
    if (d.active.vbv_fps)
      expected.rcParams.vbvBufferSize = (std::uint64_t {d.kbps} * 1000 / 60) * 350 / 100;
    assert(std::memcmp(&expected, init.encodeConfig, sizeof(expected)) == 0);
    return d.result;
  }

  void exercise(const GUID &codec, bool custom_vbv) {
    bitrate_config active {};
    active.init.version = NV_ENC_INITIALIZE_PARAMS_VER;
    active.init.encodeGUID = codec;
    active.init.encodeWidth = 3840;
    active.init.frameRateNum = 60000;
    active.init.frameRateDen = 1001;
    active.init.enablePTD = 1;
    active.config.version = NV_ENC_CONFIG_VER;
    active.config.frameIntervalP = 1;
    active.config.gopLength = NVENC_INFINITE_GOPLENGTH;
    active.config.rcParams.zeroReorderDelay = 1;
    active.config.rcParams.rateControlMode = NV_ENC_PARAMS_RC_CBR;
    active.config.rcParams.lowDelayKeyFrameScale = 1;
    active.vbv_fps = custom_vbv ? 60 : 0;
    active.vbv_increase = 250;
    active.set_target(active.config.rcParams, 75000);
    const auto initial = active.config.rcParams;
    assert(initial.vbvBufferSize == (custom_vbv ? 4375000U : 0U));

    NV_ENCODE_API_FUNCTION_LIST api {};
    api.nvEncReconfigureEncoder = reconfigure;
    driver d {active};
    d.kbps = 25000;
    assert(active.reconfigure(&d, api, d.kbps) == NV_ENC_ERR_UNSUPPORTED_PARAM && d.calls == 0);
    active.dynamic = true;
    d.result = NV_ENC_ERR_INVALID_PARAM;
    assert(active.reconfigure(&d, api, d.kbps) == d.result && d.calls == 1);
    assert(std::memcmp(&initial, &active.config.rcParams, sizeof(initial)) == 0);
    assert(active.init.encodeConfig == nullptr);
    d.result = NV_ENC_SUCCESS;
    assert(active.reconfigure(&d, api, d.kbps) == NV_ENC_SUCCESS && d.calls == 2);
    assert(active.config.rcParams.averageBitRate == 25000000);
    assert(active.reconfigure(&d, api, d.kbps) == NV_ENC_SUCCESS && d.calls == 2);
    d.kbps = 75000;
    assert(active.reconfigure(&d, api, d.kbps) == NV_ENC_SUCCESS && d.calls == 3);
    assert(std::memcmp(&initial, &active.config.rcParams, sizeof(initial)) == 0);
  }
}

int main() {
  exercise(NVENC_NAMESPACE::NV_ENC_CODEC_H264_GUID, false);
  exercise(NVENC_NAMESPACE::NV_ENC_CODEC_HEVC_GUID, true);
  std::cout << "nvenc_live_bitrate=pass\n";
}
