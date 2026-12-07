/* GPU handoff for the isolated two-process experiment. */
#include "probe.h"
#include <epoxy/gl.h>
#include <cudaGL.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/socket.h>

typedef struct ProbeGpu {
    CUdevice device;
    CUcontext context;
    CUgraphicsResource pbo;
    CUdeviceptr slot;
    CUstream stream;
    CUevent ready;
    size_t bytes;
} ProbeGpu;

static int ok(CUresult result, const char *operation) {
    if (result == CUDA_SUCCESS) return 1;
    const char *why = NULL;
    cuGetErrorString(result, &why);
    fprintf(stderr, "%s: %s (%d)\n", operation, why ? why : "CUDA error", (int)result);
    return 0;
}

void plank_probe_gpu_free(ProbeGpu *gpu) {
    if (!gpu) return;
    if (gpu->context && ok(cuCtxPushCurrent(gpu->context), "push cleanup context")) {
        if (gpu->stream) cuStreamSynchronize(gpu->stream);
        if (gpu->pbo) cuGraphicsUnregisterResource(gpu->pbo);
        if (gpu->ready) cuEventDestroy(gpu->ready);
        if (gpu->stream) cuStreamDestroy(gpu->stream);
        if (gpu->slot) cuMemFree(gpu->slot);
        CUcontext old;
        cuCtxPopCurrent(&old);
    }
    if (gpu->context) cuDevicePrimaryCtxRelease(gpu->device);
    free(gpu);
}

ProbeGpu *plank_probe_gpu_new(GLuint pbo, size_t bytes, int peer) {
    ProbeGpu *gpu = calloc(1, sizeof(*gpu));
    unsigned int count = 0;
    if (!gpu) return NULL;
    if (!ok(cuInit(0), "initialize CUDA") ||
        !ok(cuGLGetDevices(&count, &gpu->device, 1, CU_GL_DEVICE_LIST_CURRENT_FRAME),
            "match the compositor GL device to CUDA") || count != 1 ||
        !ok(cuDevicePrimaryCtxRetain(&gpu->context, gpu->device), "retain context") ||
        !ok(cuCtxPushCurrent(gpu->context), "push producer context")) goto fail;
    gpu->bytes = bytes;
    /* CUDA recommends a separate multiple-of-2-MiB allocation for IPC. */
    size_t granularity = 2U * 1024 * 1024;
    size_t capacity = (bytes + granularity - 1) / granularity * granularity;
    ProbeHello hello = {.type = PROBE_HELLO};
    int initialized =
        ok(cuDeviceGetUuid(&hello.uuid, gpu->device), "read device UUID") &&
        ok(cuStreamCreate(&gpu->stream, CU_STREAM_NON_BLOCKING), "create stream") &&
        ok(cuEventCreate(&gpu->ready, CU_EVENT_INTERPROCESS | CU_EVENT_DISABLE_TIMING), "create IPC event") &&
        ok(cuMemAlloc(&gpu->slot, capacity), "allocate dedicated frame") &&
        ok(cuGraphicsGLRegisterBuffer(&gpu->pbo, pbo, CU_GRAPHICS_REGISTER_FLAGS_READ_ONLY), "register pixel buffer") &&
        ok(cuIpcGetMemHandle(&hello.memory, gpu->slot), "export CUDA frame") &&
        ok(cuIpcGetEventHandle(&hello.ready, gpu->ready), "export ready event") &&
        send(peer, &hello, sizeof(hello), MSG_NOSIGNAL | MSG_DONTWAIT) == (ssize_t)sizeof(hello);
    CUcontext previous;
    cuCtxPopCurrent(&previous);
    if (initialized) return gpu;
fail:
    plank_probe_gpu_free(gpu);
    return NULL;
}

int plank_probe_gpu_publish(ProbeGpu *gpu) {
    if (!ok(cuCtxPushCurrent(gpu->context), "push producer context")) return 0;
    int success = ok(cuGraphicsMapResources(1, &gpu->pbo, gpu->stream), "map GL pixels");
    if (success) {
        CUdeviceptr source;
        size_t length;
        success = ok(cuGraphicsResourceGetMappedPointer(&source, &length, gpu->pbo), "get GL pixels") &&
                  length >= gpu->bytes &&
                  ok(cuMemcpyDtoDAsync(gpu->slot, source, gpu->bytes, gpu->stream), "copy frame on GPU");
        if (!ok(cuGraphicsUnmapResources(1, &gpu->pbo, gpu->stream), "release GL pixels")) success = 0;
    }
    if (success) success = ok(cuEventRecord(gpu->ready, gpu->stream), "record frame ready");
    CUcontext previous;
    cuCtxPopCurrent(&previous);
    return success;
}
