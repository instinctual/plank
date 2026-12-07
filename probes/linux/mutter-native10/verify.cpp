#include "probe.h"
#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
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
    void open(int peer) {
        ProbeHello hello = receive<ProbeHello>(peer);
        if (hello.type != PROBE_HELLO) throw std::runtime_error("missing CUDA handoff");
        check(cuInit(0), "initialize CUDA");
        int count = 0;
        check(cuDeviceGetCount(&count), "enumerate GPUs");
        for (int i = 0; i < count; ++i) {
            CUuuid uuid;
            check(cuDeviceGet(&device, i), "get GPU");
            check(cuDeviceGetUuid(&uuid, device), "read GPU UUID");
            if (std::memcmp(&uuid, &hello.uuid, sizeof(uuid)) != 0) continue;
            check(cuDevicePrimaryCtxRetain(&context, device), "retain context");
            check(cuCtxPushCurrent(context), "push consumer context");
            check(cuIpcOpenMemHandle(&slot, hello.memory, CU_IPC_MEM_LAZY_ENABLE_PEER_ACCESS), "open frame");
            check(cuIpcOpenEventHandle(&ready, hello.ready), "open completion event");
            return;
        }
        throw std::runtime_error("compositor GPU not found");
    }
    ~Receiver() {
        if (ready) cuEventDestroy(ready);
        if (slot) cuIpcCloseMemHandle(slot);
        if (context) {
            CUcontext previous;
            cuCtxPopCurrent(&previous);
            cuDevicePrimaryCtxRelease(device);
        }
    }
};
#endif

void verify(const uint32_t *pixels, int width, int height, unsigned phase, bool overlap, bool full) {
    auto pixel = [&](int x, int y) {
        const bool inset = overlap && x >= width / 4 && x < width / 4 + width / 2 &&
                           y >= height / 4 && y < height / 4 + height / 2;
        const unsigned layer = inset ? 127 : 0;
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
    const bool overlap = !std::strcmp(argv[4], "overlap");
    const char *socket_env = std::getenv("PLANK_PROBE_PEER");
    if (!socket_env) return 2;
    const int peer = std::atoi(socket_env);
    try {
        unsigned first = 0, last = 0;
        int64_t start = 0, end = 0;
        Values submitted, ready;
        {
#ifdef PLANK_PROBE_CUDA
            Receiver gpu;
            gpu.open(peer);
            std::vector<uint32_t> storage(count);
            uint32_t *pixels = storage.data();
#else
            const char *fd = std::getenv("PLANK_PROBE_PIXELS");
            if (!fd) return 2;
            auto *pixels = static_cast<uint32_t *>(mmap(nullptr, count*4, PROT_READ, MAP_SHARED, std::atoi(fd), 0));
            if (pixels == MAP_FAILED) throw std::runtime_error("cannot map software fixture");
#endif
            for (int i = 0; i < frames; ++i) {
                auto frame = receive<ProbeMessage>(peer);
                if (frame.type != PROBE_FRAME || frame.sequence <= last) throw std::runtime_error("invalid frame order");
#ifdef PLANK_PROBE_CUDA
                check(cuEventSynchronize(gpu.ready), "wait for producer");
#endif
                end = now_us();
                if (!i) { first = frame.sequence; start = end; }
                last = frame.sequence;
                if (i >= 2) {
                    submitted.push_back((frame.submitted_us-frame.capture_us)/1000.0);
                    ready.push_back((end-frame.capture_us)/1000.0);
                }
                /* Delay the first read while the compositor paints more frames. */
                if (!i && hold_ms) usleep(hold_ms*1000);
#ifdef PLANK_PROBE_CUDA
                check(cuMemcpyDtoH(pixels, gpu.slot, count*4), "download private verification copy");
#endif
                verify(pixels, width, height, frame.sequence, overlap, i == 0 || i == frames-1 || i % 60 == 0);
                if (i + 1 < frames) {
                    ProbeMessage ack{PROBE_RELEASE, last, 0, 0};
                    if (send(peer, &ack, sizeof(ack), MSG_NOSIGNAL) != sizeof(ack)) throw std::runtime_error("release failed");
                }
            }
#ifndef PLANK_PROBE_CUDA
            munmap(pixels, count*4);
#endif
        }
        ProbeMessage finish{PROBE_FINISH, last, 0, 0};
        if (send(peer, &finish, sizeof(finish), MSG_NOSIGNAL) != sizeof(finish)) return 1;
        if (hold_ms >= 80 && last-first+1 <= static_cast<unsigned>(frames)) {
            throw std::runtime_error("held-slot test did not overlap another paint");
        }
        std::printf("frames_verified=%d scene_paints=%u marker_mismatches=0 delivery_fps=%.2f\n",
                    frames, last-first+1, (frames-1)*1000000.0/(end-start));
        report("paint_to_submit", submitted);
        report("paint_to_consumer_ready", ready);
    } catch (const std::exception &error) {
        std::fprintf(stderr, "native10 consumer: %s\n", error.what()); return 1;
    }
    return 0;
}
