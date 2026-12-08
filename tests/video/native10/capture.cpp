#include "src/platform/linux/native10/selection.h"
// Production-header fixtures: no X server or GPU required.
#include "src/frame_timing.h"
#include "src/platform/linux/x11_capture_batch.h"
#include <cassert>
#include <iostream>
#include <limits>
#include <random>
#include <vector>

namespace {
std::vector<int> calls;
int fail_at = 0, mismatch = 0;
bool pending_event = false, change_during_image = false;
xcb_get_geometry_cookie_t geometry(xcb_connection_t*, xcb_drawable_t drawable) {
    calls.push_back(int(drawable)); return {drawable};
}
xcb_shm_get_image_cookie_t image(xcb_connection_t*, xcb_drawable_t drawable,
    int16_t x, int16_t y, uint16_t width, uint16_t height, uint32_t mask,
    uint8_t format, xcb_shm_seg_t segment, uint32_t offset) {
    assert(drawable == 2 && x == 4 && y == 8 && width == 16 && height == 10);
    assert(mask == ~0U && format == XCB_IMAGE_FORMAT_Z_PIXMAP && segment == 17 && offset == 0);
    calls.push_back(3); return {3};
}
template<class T> T* reply(unsigned sequence, xcb_generic_error_t** error) {
    assert((calls.size() >= 3 && calls[0] == 1 && calls[1] == 2 && calls[2] == 3) || (sequence == 3 && calls == std::vector<int>{3}));
    calls.push_back(int(sequence + 3));
    if (fail_at == int(sequence)) {
        *error = static_cast<xcb_generic_error_t*>(std::calloc(1, sizeof(xcb_generic_error_t)));
        (*error)->error_code = 8;
        return nullptr;
    }
    if (fail_at == int(sequence + 3)) return nullptr; // broken connection, no error reply
    return static_cast<T*>(std::calloc(1, sizeof(T)));
}
xcb_get_geometry_reply_t* geometry_reply(xcb_connection_t*, xcb_get_geometry_cookie_t cookie, xcb_generic_error_t** error) {
    auto* r = reply<xcb_get_geometry_reply_t>(cookie.sequence, error);
    if (r) { r->width = mismatch == int(cookie.sequence) ? 127 : 128; r->height = 64; r->depth = mismatch == 4 ? 24 : 30; }
    return r;
}
xcb_shm_get_image_reply_t* image_reply(xcb_connection_t*, xcb_shm_get_image_cookie_t cookie, xcb_generic_error_t** error) {
    auto* r = reply<xcb_shm_get_image_reply_t>(cookie.sequence, error);
    if (change_during_image) pending_event = true;
    if (r) { r->size = mismatch == 3 ? 4 : 16 * 10 * 4; r->depth = mismatch == 5 ? 24 : 30; }
    return r;
}
void capture_test() {
    const platf::x11::capture_api_t api {geometry, geometry_reply, image, image_reply};
    for (fail_at = 0; fail_at <= 6; ++fail_at) for (mismatch = 0; mismatch <= 5; ++mismatch) {
        calls.clear();
        const auto result = platf::x11::capture_batch(api, nullptr, 1, 2, 4, 8, 16, 10, 128, 64, 17);
        assert(result.valid == (fail_at == 0 && mismatch == 0));
        assert((calls == std::vector<int>{1, 2, 3, 4, 5, 6})); // drain all replies even after errors
        assert(result.geometry_wait_us >= 0 && result.image_wait_us >= 0);
    }
}
xcb_void_cookie_t watch(xcb_connection_t*, xcb_window_t window, uint32_t mask, const void* value) {
    assert((window == 1 || window == 2) && mask == XCB_CW_EVENT_MASK);
    assert(*static_cast<const uint32_t*>(value) == XCB_EVENT_MASK_STRUCTURE_NOTIFY);
    return {window};
}
xcb_generic_error_t* check_watch(xcb_connection_t*, xcb_void_cookie_t) { return nullptr; }
xcb_generic_event_t* poll_event(xcb_connection_t*) {
    if (!pending_event) return nullptr;
    pending_event = false;
    auto* event = static_cast<xcb_generic_event_t*>(std::calloc(1, sizeof(xcb_generic_event_t)));
    event->response_type = XCB_CONFIGURE_NOTIFY;
    return event;
}
void geometry_events_test() {
    platf::x11::capture_api_t api {geometry, geometry_reply, image, image_reply, watch, check_watch, poll_event};
    platf::x11::capture_geometry_t cache;
    assert(cache.subscribe(api, nullptr, 1, 2));
    auto frame = [&] { calls.clear(); return cache.snapshot(api, nullptr, 1, 2, 4, 8, 16, 10, 128, 64, 17); };
    fail_at = 0; mismatch = 0;
    assert(frame().valid && calls.size() == 6);
    assert(frame().valid && calls.size() == 2);
    pending_event = true;
    assert(frame().valid && calls.size() == 6);
    change_during_image = true;
    assert(!frame().valid && !cache.valid);
    change_during_image = false;
    assert(frame().valid && calls.size() == 6);
    pending_event = true; mismatch = 1;
    assert(!frame().valid && !cache.valid);
    mismatch = 0;
}

void cached_capture_test() {
    platf::x11::capture_api_t api {geometry, geometry_reply, image, image_reply};
    // Steady state still verifies every image's depth/size and consumes errors.
    fail_at = 0; mismatch = 0; calls.clear();
    assert(platf::x11::capture_batch(api, nullptr, 1, 2, 4, 8, 16, 10, 128, 64, 17, false).valid);
    assert((calls == std::vector<int>{3, 6}));
    for (const int bad : {3, 5}) {
        mismatch = bad; calls.clear();
        assert(!platf::x11::capture_batch(api, nullptr, 1, 2, 4, 8, 16, 10, 128, 64, 17, false).valid);
    }
    mismatch = 0; fail_at = 3; calls.clear();
    assert(!platf::x11::capture_batch(api, nullptr, 1, 2, 4, 8, 16, 10, 128, 64, 17, false).valid);
    fail_at = 0;
}

void timing_test() {
    video::timing_samples_t samples;
    static_assert(sizeof(samples) < 17000);
    assert(samples.summary().count == 0);
    samples.push_back(-1); samples.push_back(std::numeric_limits<double>::infinity()); samples.push_back(std::numeric_limits<double>::quiet_NaN());
    assert(samples.size() == 0);
    constexpr unsigned count = 1000000;
    for (unsigned i = 1; i <= count; ++i) samples.push_back(i);
    const auto summary = samples.summary();
    assert(summary.count == count && summary.window_samples == 2048);
    assert(summary.mean == (count + 1.0) / 2 && summary.maximum == count);
    assert(summary.p50 == count - 1024 && summary.p95 == count - 102 && summary.p99 == count - 20);
    assert(summary.over_budget == count - 16666);
}
}
int main() {
    using platf::native10::prefer_greeter_nvfbc;
    static_assert(prefer_greeter_nvfbc(true, true, true, true));
    static_assert(!prefer_greeter_nvfbc(false, true, true, true));
    static_assert(!prefer_greeter_nvfbc(true, false, true, true));
    static_assert(!prefer_greeter_nvfbc(true, true, false, true));
    static_assert(!prefer_greeter_nvfbc(true, true, true, false));
    capture_test();
    cached_capture_test();
    geometry_events_test();
    timing_test();
    std::cout << "native10 capture and bounded timing passed\n";
}
