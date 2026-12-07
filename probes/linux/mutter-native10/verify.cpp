#include "probe.h"
#ifdef PLANK_PROBE_CUDA
#include "encode.h"
#endif
#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <vector>
#include <sys/mman.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

namespace {
using Values = std::vector<double>;

int64_t now_us() {
    timespec stamp;
    if (clock_gettime(CLOCK_MONOTONIC, &stamp)) throw std::runtime_error("CLOCK_MONOTONIC failed");
    return stamp.tv_sec * INT64_C(1000000) + stamp.tv_nsec / 1000;
}

template <typename T> T receive(int peer) {
    T message{};
    ssize_t n;
    do { n = recv(peer, &message, sizeof(message), MSG_TRUNC); } while (n < 0 && errno == EINTR);
    if (n != sizeof(message)) throw std::runtime_error("producer closed or sent an invalid record");
    return message;
}

void release(int peer, unsigned sequence, bool finish = false) {
    ProbeMessage ack{};
    ack.type = finish ? PROBE_FINISH : PROBE_RELEASE;
    ack.sequence = sequence;
    if (send(peer, &ack, sizeof(ack), MSG_NOSIGNAL) != sizeof(ack))
        throw std::runtime_error("frame release failed");
}

#ifdef PLANK_PROBE_CUDA
void check(CUresult status, const char *operation) {
    if (status != CUDA_SUCCESS) {
        const char *reason = nullptr;
        cuGetErrorString(status, &reason);
        throw std::runtime_error(std::string(operation) + ": " + (reason ? reason : "CUDA error"));
    }
}

struct Receiver {
    CUdevice device{};
    CUcontext context{};
    CUdeviceptr slot{};
    CUevent ready{};
    void *shared = nullptr;
    size_t bytes = 0;
    bool registered = false;
    void open(int peer, size_t length) {
        bytes = length;
        const bool roundtrip = std::getenv("PLANK_PROBE_ROUNDTRIP") != nullptr;
        ProbeHello hello{};
        if (!roundtrip) {
            hello = receive<ProbeHello>(peer);
            if (hello.type != PROBE_HELLO) throw std::runtime_error("missing CUDA handoff");
        }
        check(cuInit(0), "initialize CUDA");
        int count = 0;
        check(cuDeviceGetCount(&count), "enumerate GPUs");
        if (roundtrip && count != 1) throw std::runtime_error("roundtrip control requires a single GPU");
        for (int i = 0; i < count; ++i) {
            CUuuid uuid;
            check(cuDeviceGet(&device, i), "get GPU");
            check(cuDeviceGetUuid(&uuid, device), "read GPU UUID");
            if (!roundtrip && std::memcmp(&uuid, &hello.uuid, sizeof(uuid)) != 0) continue;
            check(cuDevicePrimaryCtxRetain(&context, device), "retain context");
            check(cuCtxPushCurrent(context), "push consumer context");
            if (roundtrip) {
                const char *fd = std::getenv("PLANK_PROBE_PIXELS");
                if (!fd) throw std::runtime_error("missing shared pixels");
                shared = mmap(nullptr, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, std::atoi(fd), 0);
                if (shared == MAP_FAILED) throw std::runtime_error("cannot map shared pixels");
                check(cuMemHostRegister(shared, bytes, CU_MEMHOSTREGISTER_PORTABLE), "pin shared pixels");
                registered = true;
                check(cuMemAlloc(&slot, bytes), "allocate uploaded frame");
            } else {
                check(cuIpcOpenMemHandle(&slot, hello.memory, CU_IPC_MEM_LAZY_ENABLE_PEER_ACCESS), "open frame");
                check(cuIpcOpenEventHandle(&ready, hello.ready), "open completion event");
            }
            return;
        }
        throw std::runtime_error("compositor GPU not found");
    }
    void wait() {
        if (ready) check(cuEventSynchronize(ready), "wait for producer");
        else check(cuMemcpyHtoD(slot, shared, bytes), "upload the shared frame");
    }
    ~Receiver() {
        if (ready) cuEventDestroy(ready);
        if (slot) {
            if (shared) cuMemFree(slot);
            else cuIpcCloseMemHandle(slot);
        }
        if (registered) cuMemHostUnregister(shared);
        if (shared && shared != MAP_FAILED) munmap(shared, bytes);
        if (context) {
            CUcontext previous;
            cuCtxPopCurrent(&previous);
            cuDevicePrimaryCtxRelease(device);
        }
    }
};
#endif

int window_phase(const uint32_t *pixels, int width, int x, int y, int layer) {
    int value = (int(pixels[size_t(y)*width+x] & 1023) - x - layer) & 1023;
    for (int phase : {17, 641}) if (std::abs(value-phase) <= 4) return phase;
    return -1;
}

void verify(const uint32_t *pixels, int width, int height, unsigned base_phase,
            unsigned overlay_phase, bool overlap, bool full) {
    auto pixel = [&](int x, int y) {
        const bool inset = overlap && x >= width / 4 && x < width / 4 + width / 2 &&
                           y >= height / 4 && y < height / 4 + height / 2;
        const unsigned layer = inset ? 127 : 0;
        const unsigned phase = inset ? overlay_phase : base_phase;
        const unsigned red = (x + phase + layer) & 1023;
        const unsigned green = (3*x + y + 5*phase + layer) & 1023;
        const unsigned blue = (7*x + 3*y + 11*phase + layer) & 1023;
        const unsigned expected = red | (green << 10) | (blue << 20);
        const unsigned actual = pixels[size_t(y)*width + x] & 0x3fffffff;
        if (actual != expected) {
            std::fprintf(stderr, "frame=%u pixel=%d,%d expected=%u/%u/%u actual=%u/%u/%u\n",
                         phase, x, y, red, green, blue, actual & 1023, (actual >> 10) & 1023, actual >> 20);
            throw std::runtime_error("RGB10 precision, composition or frame marker mismatch");
        }
    };
    for (int y = 0; y < height; ++y) {
        if (full || y == height/2 || y == 0 || y == height-1) {
            for (int x = 0; x < width; ++x) pixel(x, y);
        } else {
            for (int x : {0, width/4, width/2, width-1}) pixel(x, y);
        }
    }
}

void report(const char *name, Values v) {
    std::sort(v.begin(), v.end());
    auto p = [&](size_t n) { return v[(v.size()*n + 99)/100 - 1]; };
    std::printf("%s_ms p50=%.3f p95=%.3f p99=%.3f\n", name, p(50), p(95), p(99));
}
}

int main(int argc, char **argv) {
    if (argc != 6) return 2;
    const int width = std::atoi(argv[1]), height = std::atoi(argv[2]), frames = std::atoi(argv[3]);
    const int hold_ms = std::atoi(argv[5]);
    if (width < 1024 || width > 5120 || height < 64 || height > 2160 ||
        frames < 4 || frames > 36000 || hold_ms < 0 || hold_ms > 2000) return 2;
    const size_t count = size_t(width)*height;
    const bool overlap = std::strstr(argv[4], "overlap") != nullptr;
    const bool external = !std::strncmp(argv[4], "x11-", 4);
    const bool timing_only = std::getenv("PLANK_PROBE_TIMING_ONLY") != nullptr;
    if (external && timing_only) return 2;
    const char *socket_env = std::getenv("PLANK_PROBE_PEER");
    if (!socket_env) return 2;
    const int peer = std::atoi(socket_env);
    try {
        unsigned first = 0, last = 0, warmup = 0, transitions = 0, overlay_transitions = 0, scored = 0;
        int previous_phase = -1, previous_overlay = -1;
        int64_t start = 0, end = 0;
        Values submitted, ready;
#ifdef PLANK_PROBE_CUDA
        Values encode_submit;
        uint64_t coded_bytes = 0;
        unsigned coded_pictures = 0;
#endif
        {
#ifdef PLANK_PROBE_CUDA
            Receiver gpu;
            gpu.open(peer, count*4);
            std::unique_ptr<ProbeEncoder> encoder;
            if (const char *cubin = std::getenv("PLANK_PROBE_CUBIN")) {
                encoder = std::make_unique<ProbeEncoder>();
                encoder->open(gpu.context, cubin, width, height);
            }
            std::vector<uint32_t> storage(count);
            uint32_t *pixels = storage.data();
#else
            const char *fd = std::getenv("PLANK_PROBE_PIXELS");
            if (!fd) return 2;
            auto *pixels = static_cast<uint32_t *>(mmap(nullptr, count*4, PROT_READ, MAP_SHARED, std::atoi(fd), 0));
            if (pixels == MAP_FAILED) throw std::runtime_error("cannot map software fixture");
#endif
            for (int i = 0; i < frames;) {
                auto frame = receive<ProbeMessage>(peer);
                if (frame.type != PROBE_FRAME || frame.sequence <= last) throw std::runtime_error("invalid frame order");
                if (i == 1 && !external && hold_ms >= 80 && frame.previous_lease_skips == 0)
                    throw std::runtime_error("no compositor paint attempted during the deliberately held first frame");
#ifdef PLANK_PROBE_CUDA
                gpu.wait();
#endif
                end = now_us();
                last = frame.sequence;
                /* Delay the first read while the compositor paints more frames. */
                if (!i && !warmup && hold_ms) usleep(hold_ms*1000);
                const bool score = !timing_only || i == 0 || i == frames-1;
#ifdef PLANK_PROBE_CUDA
                if (encoder) {
                    encoder->submit(gpu.slot, frame.sequence);
                    if (i >= 2) encode_submit.push_back((now_us()-frame.capture_us)/1000.0);
                    encoder->drain(std::getenv("PLANK_PROBE_SAMPLE"));
                    coded_bytes = encoder->bytes;
                    ++coded_pictures;
                }
                if (score) check(cuMemcpyDtoH(pixels, gpu.slot, count*4), "download private verification copy");
#endif
                int phase = external ? window_phase(pixels, width, 0, 0, 0) : static_cast<int>(frame.sequence);
                int overlay = external && overlap ? window_phase(pixels, width, width/2, height/2, 127) : phase;
                if (phase < 0 || overlay < 0) {
                    if (external && i == 0 && ++warmup <= 120) {
                        release(peer, last);
                        continue;  /* The external window has not yet supplied its first frame. */
                    }
                    throw std::runtime_error("external window marker missing");
                }
                if (!i) { first = frame.sequence; start = end; }
                if (previous_phase >= 0 && phase != previous_phase) ++transitions;
                if (previous_overlay >= 0 && overlay != previous_overlay) ++overlay_transitions;
                previous_phase = phase;
                previous_overlay = overlay;
                if (i >= 2) {
                    submitted.push_back((frame.submitted_us-frame.capture_us)/1000.0);
                    ready.push_back((end-frame.capture_us)/1000.0);
                }
                if (score) {
                    verify(pixels, width, height, phase, overlay, overlap, i == 0 || i == frames-1 || i % 60 == 0);
                    ++scored;
                }
                ++i;
                if (i < frames) release(peer, last);
            }
#ifndef PLANK_PROBE_CUDA
            munmap(pixels, count*4);
#endif
        }
        release(peer, last, true);
        if (external && (transitions == 0 || (overlap && overlay_transitions == 0))) {
            throw std::runtime_error("external window never changed frames");
        }
        if (external) std::printf("startup_paints=%u window_transitions=%u/%u\n", warmup, transitions, overlay_transitions);
        std::printf("frames_received=%d frames_verified=%u scene_paints=%u marker_mismatches=0 delivery_fps=%.2f\n",
                    frames, scored, last-first+1, (frames-1)*1000000.0/(end-start));
        report("paint_to_submit", submitted);
        report("paint_to_consumer_ready", ready);
#ifdef PLANK_PROBE_CUDA
        if (!encode_submit.empty()) {
            std::printf("pictures_encoded=%u bitstream_bytes=%llu\n", coded_pictures, static_cast<unsigned long long>(coded_bytes));
            report("paint_to_nvenc_submit", encode_submit);
        }
#endif
    } catch (const std::exception &error) {
        std::fprintf(stderr, "native10 consumer: %s\n", error.what()); return 1;
    }
    return 0;
}
