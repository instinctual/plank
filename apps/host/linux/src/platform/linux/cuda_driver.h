/**
 * @file src/platform/linux/cuda_driver.h
 * @brief Own the Linux CUDA function table across capture and encoder lifetimes.
 */
#pragma once

#include <ffnvcodec/dynlink_loader.h>
#include <mutex>

namespace cuda {
  /** @brief Publish a completely initialized table once. A failed probe can retry. */
  class driver_functions {
  public:
    /** @brief Release the driver after all video workers have stopped. */
    ~driver_functions() {
      cuda_free_functions(&functions);
    }

    /** @brief Return the CUDA startup status, or -1 when the driver library cannot load. */
    int initialize() {
      std::lock_guard lock {mutex};
      if (functions) return CUDA_SUCCESS;

      // The FFmpeg loader frees *out before populating a fresh table.
      // Never pass it a table visible to another worker.
      CudaFunctions *candidate = nullptr;
      if (cuda_load_functions(&candidate, nullptr)) return -1;
      const auto status = candidate->cuInit(0);
      if (status == CUDA_SUCCESS) {
        functions = candidate;
      } else {
        cuda_free_functions(&candidate);
      }
      return status;
    }

    /** @brief Access the immutable table after initialize() succeeds. */
    const CudaFunctions *operator->() const {
      return functions;
    }

  private:
    std::mutex mutex;  ///< Serializes initialization and retries.
    CudaFunctions *functions = nullptr;  ///< Valid for the rest of the process after publication.
  };
}  // namespace cuda
