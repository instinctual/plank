/* Hardware qualification only. Read back the Host-owned image to verify exact RGB10
 * and frame coherence through the production request, CUDA import and pool-copy path. */
#include "receiver.h"
#include <cuda.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc != 5) return 2;
    uid_t uid = strtoul(argv[1], NULL, 10);
    int width = atoi(argv[3]), height = atoi(argv[4]);
    struct plank_capture_record region = {.width=width, .height=height,
        .desktop_width=width, .desktop_height=height};
    if (!plank_capture_geometry(&region)) return 2;
    struct plank_capture_receiver r;
    int status = 0;
    for (int i = 0; i < 100 && !status; ++i) {
        status = plank_capture_receiver_open(&r, uid, argv[2], region);
        if (!status) usleep(100000);
    }
    if (status != 1) { fprintf(stderr, "capture handshake failed (%d)\n", status); return 1; }
    size_t bytes = (size_t)width * height * 4;
    uint32_t *pixels = malloc(bytes);
    uintptr_t image = plank_capture_gpu_image(r.gpu);
    CUcontext context; CUdevice device;
    if (!pixels || !image || cuDeviceGet(&device, 0) ||
        cuDevicePrimaryCtxRetain(&context, device) || cuCtxPushCurrent(context)) return 1;
    unsigned last_phase = 0, changed = 0;
    for (int n = 0; n < 120; ++n) {
        if ((n && !plank_capture_receiver_next(&r)) || !plank_capture_gpu_copy(r.gpu, image) ||
            cuMemcpyDtoH(pixels, image, bytes)) return 1;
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
    cuCtxPopCurrent(&context);
    cuDevicePrimaryCtxRelease(device);
    plank_capture_receiver_disconnect(&r);
    plank_capture_gpu_image_free(r.gpu, image);
    plank_capture_gpu_free(r.gpu);
    free(pixels);
    printf("compositor_session_check=%s dimensions=%dx%d frames=120 changed=%u\n",
           changed == 119 ? "pass" : "fail", width,height,changed);
    return changed != 119;
}
