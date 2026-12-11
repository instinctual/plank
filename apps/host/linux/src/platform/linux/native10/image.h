/** @file GPU-only frame shared by native compositor capture and the direct NVENC converter. */
#pragma once

#include "gpu.h"
#include "src/platform/common.h"

namespace platf {
  /** @brief Own one encoder image independently of the compositor's reusable publication slot. */
  struct compositor_image_t final: img_t {
    explicit compositor_image_t(std::shared_ptr<plank_capture_gpu> gpu):
        owner(std::move(gpu)),
        address(plank_capture_gpu_image(owner.get())) {
    }

    ~compositor_image_t() override {
      plank_capture_gpu_image_free(owner.get(), address);
    }

    std::shared_ptr<plank_capture_gpu> owner;  ///< Keeps the GPU context alive through encoder teardown.
    uintptr_t address;  ///< GPU-only allocation. The CPU data member remains null.
  };
}  // namespace platf
