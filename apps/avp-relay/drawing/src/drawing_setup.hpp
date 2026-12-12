// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include "drawing_enrollment.hpp"
#include "drawing_status_server.hpp"

#include <chrono>
#include <condition_variable>
#include <mutex>
#include <thread>

// The listener thread services these local endpoints between sessions. While
// it is inside the blocking stream loop (including backpressure), this scope
// alone owns them. Public status is a startup snapshot. Enrollment may cancel
// a pending grant, but it cannot create one or start another capture.
class PltrSetupDuringDrawing {
public:
    PltrSetupDuringDrawing(PltrDrawingStatusServer &status, PltrDrawingEnrollment &enrollment)
        : worker_([this, &status, &enrollment] {
            std::unique_lock<std::mutex> lock(mutex_);
            while (!stopping_) {
                using namespace std::chrono;
                const auto now = duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
                status.service(now);
                enrollment.service(now, true);
                wake_.wait_for(lock, milliseconds(20), [this] { return stopping_; });
            }
        }) {}

    ~PltrSetupDuringDrawing() {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            stopping_ = true;
        }
        wake_.notify_one();
        worker_.join();
    }

    PltrSetupDuringDrawing(const PltrSetupDuringDrawing &) = delete;
    PltrSetupDuringDrawing &operator=(const PltrSetupDuringDrawing &) = delete;

private:
    std::mutex mutex_;
    std::condition_variable wake_;
    bool stopping_ = false;
    std::thread worker_;
};
