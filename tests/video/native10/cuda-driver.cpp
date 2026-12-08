#include <ffnvcodec/dynlink_cuda.h>
#include <atomic>
#include <cassert>
#include <cstring>
#include <iostream>
#include <thread>
#include <vector>

namespace {
  std::atomic<unsigned> opens {}, closes {}, inits {}, destroyed {};
  bool library_available {}, gpu_available {};

  CUresult CUDAAPI init(unsigned) {
    ++inits;
    return gpu_available ? CUDA_SUCCESS : CUDA_ERROR_NOT_READY;
  }
  CUresult CUDAAPI destroy(CUevent) {
    ++destroyed;
    return CUDA_SUCCESS;
  }
  void *open_library(const char *) {
    ++opens;
    return library_available ? &library_available : nullptr;
  }
  void *symbol(void *, const char *name) {
    if (std::strcmp(name, "cuEventDestroy_v2") == 0) return reinterpret_cast<void *>(&destroy);
    // Only cuInit and cuEventDestroy are called in this fixture.
    return reinterpret_cast<void *>(&init);
  }
}

#define FFNV_LOAD_FUNC(path) open_library(path)
#define FFNV_SYM_FUNC(lib, name) symbol(lib, name)
#define FFNV_FREE_FUNC(lib) ((void)(lib), ++closes)
#define FFNV_LOG_FUNC(ctx, ...) ((void)(ctx))
#define FFNV_DEBUG_LOG_FUNC(ctx, ...) ((void)(ctx))
#include "src/platform/linux/cuda_driver.h"

int main() {
  {
    cuda::driver_functions driver;
    assert(driver.initialize() == -1);
    library_available = true;
    assert(driver.initialize() == CUDA_ERROR_NOT_READY);
    assert(closes == 1 && inits == 1);
    gpu_available = true;
    std::vector<std::thread> workers;
    for (unsigned i = 0; i < 8; ++i) {
      workers.emplace_back([&] {
        for (unsigned j = 0; j < 250; ++j) {
          assert(driver.initialize() == CUDA_SUCCESS);
          assert(driver->cuEventDestroy(nullptr) == CUDA_SUCCESS);
        }
      });
    }
    for (auto &thread : workers) thread.join();
    assert(opens == 3 && inits == 2 && closes == 1 && destroyed == 2000);
  }
  assert(closes == 2);
  std::cout << "cuda_driver_retry_and_shared_lifetime=pass\n";
}
