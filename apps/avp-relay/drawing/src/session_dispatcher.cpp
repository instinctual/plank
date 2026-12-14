#include "session_dispatcher.hpp"

#include <cstdio>
#include <cstring>
#include <exception>
#include <utility>

PltrSessionDispatcher::PltrSessionDispatcher(
    std::function<void()> wake,
    LinuxRawWacomInput::GenerationProvider generation_provider,
    std::string capture_lease_name)
    : wake_(std::move(wake)),
      generation_provider_(std::move(generation_provider)),
      capture_lease_(std::move(capture_lease_name)) {}

PltrSessionDispatcher::~PltrSessionDispatcher() { close(); }

bool PltrSessionDispatcher::startTablet(bool active, bool wait_if_busy) {
    int lease_error = 0;
    const auto acquired = capture_lease_.acquire(&lease_error);
    if (acquired == PltrCaptureLease::AcquireResult::Busy && wait_if_busy) {
        // Let keyboard and mouse work during a temporary Setup tablet test.
        retry_at_ = std::chrono::steady_clock::now() + std::chrono::seconds(1);
        return true;
    }
    if (acquired != PltrCaptureLease::AcquireResult::Acquired) {
        std::fprintf(stderr, "Wacom capture lease unavailable (%s)\n",
                     acquired == PltrCaptureLease::AcquireResult::Busy ? "busy" : std::strerror(lease_error));
        return false;
    }
    try {
        worker_ = std::make_unique<PltrWorkerBridge>(wake_, generation_provider_);
        worker_->setActive(active);
        return true;
    } catch (const std::exception &error) {
        std::fprintf(stderr, "Wacom worker failed to start: %s\n", error.what());
    } catch (...) {
        std::fputs("Wacom worker failed to start\n", stderr);
    }
    worker_.reset();
    capture_lease_.release();
    return false;
}

bool PltrSessionDispatcher::accept(const PltrFrame &frame) {
    if (ended_) return false;
    switch (frame.type) {
    case PLTR_ROUTE:
        if (frame.payload_size != 5) return false;
        // Stop the old reader and discard its queued reports before ACK.
        // The next Host gets fresh descriptors and a new generation.
        worker_.reset();
        capture_lease_.release();
        retry_at_ = {};
        return !(frame.payload[0] & PLTR_DEVICE_WACOM) || startTablet(true, true);
    case PLTR_SESSION_READY:
        return !worker_ && frame.payload_size == 5 && startTablet(frame.payload[4] != 0, false);
    case PLTR_SESSION_ACTIVE:
        if (!worker_ || frame.payload_size != 1) return false;
        worker_->setActive(frame.payload[0] != 0);
        return true;
    case PLTR_RECONNECT_BEGIN:
        if (!worker_ || frame.payload_size != 0) return false;
        worker_->beginReconnect();
        return true;
    case PLTR_RECONNECT_FINISH:
        if (!worker_ || frame.payload_size != 0) return false;
        worker_->finishReconnect();
        return true;
    case PLTR_HOST_FRAME:
        if (!worker_ || frame.payload_size == 0) return false;
        worker_->handleControl(frame.payload, frame.payload_size);
        return true;
    case PLTR_SESSION_END:
    case PLTR_GOODBYE:
        close();
        return true;
    case PLTR_PING:
    case PLTR_PONG:
        return true;
    default:
        return false;
    }
}

int PltrSessionDispatcher::next(PltrLink &link, std::uint8_t *out,
                                 std::size_t capacity, std::size_t *written) {
    if (out == nullptr || written == nullptr || ended_ || failed()) return -1;
    *written = 0;
    if (!worker_ && link.relay_session.route) {
        if (!(link.relay_session.devices & PLTR_DEVICE_WACOM) ||
            std::chrono::steady_clock::now() < retry_at_) return 0;
        if (!startTablet(true, true)) return -1;
        if (!worker_) return 0;
    }
    if (!worker_) return -1;
    PltrQueuedTabletFrame frame;
    if (!worker_->pop(frame)) return 0;
    // The queue is single-use. A failed encryption must close the link rather
    // than silently discard this tablet report and continue with later ones.
    return pltr_link_send(&link, PLTR_CLIENT_FRAME,
                           frame.payload.data(), frame.payload.size(),
                           out, capacity, written) == 0 ? 1 : -1;
}

void PltrSessionDispatcher::close() {
    ended_ = true;
    worker_.reset();
    capture_lease_.release();
}

bool PltrSessionDispatcher::failed() const {
    return worker_ && worker_->failed();
}

PltrWorkerStatus PltrSessionDispatcher::status() const {
    return worker_ ? worker_->status() : PltrWorkerStatus{};
}
