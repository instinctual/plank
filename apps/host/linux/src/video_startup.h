/**
 * @file src/video_startup.h
 * @brief Publish a worker's qualified capture and encoder state to session readers.
 */
#pragma once

#include <algorithm>
#include <atomic>
#include <chrono>

namespace video {
  /** @brief One writer qualifies video at startup. Session readers only observe the result. */
  class startup_readiness_t {
  public:
    /** @brief A successful probe publishes all capture and encoder capabilities together. */
    bool ready() const {
      return qualified.load(std::memory_order_acquire);
    }

    /** @brief Run the real probe on the startup thread until its first success. */
    template<class Probe>
    void try_probe(Probe &probe) {
      if (!ready() && probe()) {
        qualified.store(true, std::memory_order_release);
      }
    }

    /** @brief Retry failed startup probes with an interruptible backoff capped at thirty seconds. */
    template<class Probe, class WaitForShutdown>
    void recover(Probe &probe, WaitForShutdown wait_for_shutdown) {
      using namespace std::chrono_literals;
      for (auto delay = 1s; !ready() && !wait_for_shutdown(delay); delay = std::min(2 * delay, 30s)) {
        try_probe(probe);
      }
    }

  private:
    std::atomic_bool qualified {false};  ///< Set once per media worker.
  };
}  // namespace video
