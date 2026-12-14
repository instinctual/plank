/**
 * @file src/capture_display.h
 * @brief Coordinate capture display ownership with the encoder.
 */
#pragma once

#include <chrono>
#include <condition_variable>
#include <memory>
#include <mutex>

namespace video {
  /**
   * @brief Publish a display without extending its lifetime. A withdrawal and
   *        an encoder acquiring a strong reference are ordered by the same lock.
   * @tparam Display Backend display owned by the capture thread.
   */
  template<class Display>
  class capture_display_t {
  public:
    /** @brief Wake encoders as soon as a new backend is ready. */
    void publish(const std::shared_ptr<Display> &display) {
      {
        std::lock_guard lock {mutex};
        current = display;
      }
      ready.notify_all();
    }

    /** @brief Block new owners before waiting for previous users to finish. */
    void withdraw() {
      std::lock_guard lock {mutex};
      current.reset();
    }

    /** @brief Tell an active encoder when capture needs its display back. */
    bool withdrawn() const {
      std::lock_guard lock {mutex};
      return current.expired();
    }

    /**
     * @brief Obtain the current display, with a bounded wait for startup or reconfiguration.
     * @param timeout Maximum time before rechecking session shutdown.
     * @return Strong reference or null when the backend is still unavailable.
     */
    std::shared_ptr<Display> acquire_for(std::chrono::milliseconds timeout) {
      std::unique_lock lock {mutex};
      std::shared_ptr<Display> result;
      ready.wait_for(lock, timeout, [&] {
        result = current.lock();
        return static_cast<bool>(result);
      });
      return result;
    }

  private:
    mutable std::mutex mutex;
    std::condition_variable ready;
    std::weak_ptr<Display> current;
  };
}  // namespace video
