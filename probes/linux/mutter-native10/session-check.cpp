/* Hardware qualification only. Read back the Host-owned image to verify exact RGB10
 * and frame coherence through the production request, CUDA import and pool-copy path. */
#include "receiver.h"
#include "encode.h"
#include <memory>
#include <exception>
#include <cuda.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int run(int argc, char **argv) {
    if (argc != 5 && argc != 7) return 2;
    uid_t uid = strtoul(argv[1], NULL, 10);
    int width = atoi(argv[3]), height = atoi(argv[4]);
    plank_capture_record region {};
    region.width = region.desktop_width = width;
    region.height = region.desktop_height = height;
    if (!plank_capture_geometry(&region)) return 2;
    struct plank_capture_receiver r;
    int status = 0;
    for (int i = 0; i < 100 && !status; ++i) {
        status = plank_capture_receiver_open(&r, uid, argv[2], region);
        if (!status) usleep(100000);
    }
    if (status != 1) { fprintf(stderr, "capture handshake failed (%d)\n", status); return 1; }
    size_t bytes = (size_t)width * height * 4;
    auto pixels = std::make_unique<uint32_t[]>(bytes / sizeof(uint32_t));
    uintptr_t image = plank_capture_gpu_image(r.gpu);
    CUcontext context; CUdevice device;
    if (!pixels || !image || cuDeviceGet(&device, 0) ||
        cuDevicePrimaryCtxRetain(&context, device) || cuCtxPushCurrent(context)) return 1;
    std::unique_ptr<ProbeEncoder> encoder;
    if (argc == 7) {
        encoder = std::make_unique<ProbeEncoder>();
        encoder->open(context, argv[5], width, height);
    }
    unsigned last_phase = 0, changed = 0;
    for (int n = 0; n < 120; ++n) {
        if ((n && !plank_capture_receiver_next(&r)) || !plank_capture_gpu_copy(r.gpu, image) ||
            cuMemcpyDtoH(pixels.get(), image, bytes)) return 1;
        if (encoder) {
            encoder->submit(image, n);
            encoder->drain(n ? nullptr : argv[6]);
        }
        unsigned phase = pixels[0] & 1023;
        if (n && phase != last_phase) ++changed;
        last_phase = phase;
        for (int y = 0; y < height; ++y) {
            int step = (n == 0 || n == 119 || y == height/2) ? 1 : 47;
            for (int x = 0; x < width; x += step) {
                unsigned red = (x + phase) & 1023, green = (3*x + y + 5*phase) & 1023;
                unsigned blue = (7*x + 3*y + 11*phase) & 1023;
                if ((pixels[(size_t)y*width+x] & 0x3fffffffU) != (red | green<<10 | blue<<20)) {
                    fprintf(stderr, "mixed or incorrect RGB10 at frame %d pixel %d,%d\n", n,x,y);
                    return 1;
                }
            }
        }
    }
    if (encoder) printf("native10_nvenc_pictures=120 encoded_bytes=%llu\n", (unsigned long long)encoder->bytes);
    encoder.reset();
    cuCtxPopCurrent(&context);
    cuDevicePrimaryCtxRelease(device);
    plank_capture_receiver_disconnect(&r);
    plank_capture_gpu_image_free(r.gpu, image);
    plank_capture_gpu_free(r.gpu);
    printf("compositor_session_check=%s dimensions=%dx%d frames=120 changed=%u\n",
           changed == 119 ? "pass" : "fail", width,height,changed);
    return changed != 119;
}

int main(int argc, char **argv) {
    try { return run(argc, argv); }
    catch (const std::exception &e) {
        fprintf(stderr, "Native10 session qualification: %s\n", e.what());
        return 1;
    }
}
