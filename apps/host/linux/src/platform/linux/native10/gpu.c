/** @file Private RGB10 GPU storage, shared by OS descriptor with one desktop. */
#include "gpu.h"
#include <cuda.h>
#include <cudaGL.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

/* Resolve the driver at runtime. The Rocky package also supports driver installs outside RPM. */
#define DRIVER_FUNCTIONS(F) \
    F(cuInit) F(cuDeviceGet) F(cuGLGetDevices) F(cuDevicePrimaryCtxRetain) \
    F(cuDevicePrimaryCtxRelease) F(cuCtxPushCurrent) F(cuCtxPopCurrent) \
    F(cuMemGetAllocationGranularity) F(cuMemCreate) F(cuMemRelease) \
    F(cuMemAddressReserve) F(cuMemAddressFree) F(cuMemMap) F(cuMemUnmap) F(cuMemSetAccess) \
    F(cuMemExportToShareableHandle) F(cuMemImportFromShareableHandle) \
    F(cuMemAlloc) F(cuMemFree) F(cuMemsetD8) F(cuMemcpyDtoDAsync) \
    F(cuStreamCreate) F(cuStreamDestroy) F(cuStreamQuery) F(cuStreamSynchronize) \
    F(cuGraphicsGLRegisterBuffer) F(cuGraphicsUnregisterResource) F(cuGraphicsMapResources) \
    F(cuGraphicsResourceGetMappedPointer) F(cuGraphicsUnmapResources)
#define STR1(s) #s
#define STR(s) STR1(s)
struct plank_capture_gpu {
    void *driver;
#define DECLARE(fn) __typeof__(&fn) fn;
    DRIVER_FUNCTIONS(DECLARE)
#undef DECLARE
    CUdevice device;
    CUcontext ctx;
    CUstream stream;
    CUgraphicsResource pbo;
    CUmemGenericAllocationHandle storage;
    CUdeviceptr slot;
    size_t bytes, capacity;
    bool mapped;
};

static bool succeeded(CUresult r, const char *op) {
    if (r == CUDA_SUCCESS) return true;
    fprintf(stderr, "PLANK compositor capture: %s returned CUDA error %d\n", op, (int)r);
    return false;
}
#define OK(g, fn, ...) succeeded((g)->fn(__VA_ARGS__), #fn)

static void pop(struct plank_capture_gpu *g) {
    CUcontext previous;
    g->cuCtxPopCurrent(&previous);
}

void plank_capture_gpu_free(struct plank_capture_gpu *g) {
    if (!g) return;
    if (g->ctx && OK(g, cuCtxPushCurrent, g->ctx)) {
        if (g->stream) g->cuStreamSynchronize(g->stream);
        if (g->pbo) g->cuGraphicsUnregisterResource(g->pbo);
        if (g->mapped) g->cuMemUnmap(g->slot, g->capacity);
        if (g->slot) g->cuMemAddressFree(g->slot, g->capacity);
        if (g->storage) g->cuMemRelease(g->storage);
        if (g->stream) g->cuStreamDestroy(g->stream);
        pop(g);
    }
    if (g->ctx) g->cuDevicePrimaryCtxRelease(g->device);
    if (g->driver) dlclose(g->driver);
    free(g);
}

static struct plank_capture_gpu *open_slot(size_t bytes, int input_fd, int *output_fd, unsigned pbo) {
    if (output_fd) *output_fd = -1;
    if (!bytes || bytes > 64U * 1024 * 1024) return NULL;
    struct plank_capture_gpu *g = calloc(1, sizeof(*g));
    if (!g) return NULL;
    g->driver = dlopen("libcuda.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!g->driver) goto fail;
#define LOAD(fn) if (!(g->fn = dlsym(g->driver, STR(fn)))) goto fail;
    DRIVER_FUNCTIONS(LOAD)
#undef LOAD
    if (!OK(g, cuInit, 0)) goto fail;
    unsigned count = 0;
    if (pbo) {
        if (!OK(g, cuGLGetDevices, &count, &g->device, 1, CU_GL_DEVICE_LIST_CURRENT_FRAME) || count != 1) goto fail;
    } else if (!OK(g, cuDeviceGet, &g->device, 0)) goto fail;
    if (!OK(g, cuDevicePrimaryCtxRetain, &g->ctx, g->device) || !OK(g, cuCtxPushCurrent, g->ctx)) goto fail;
    CUmemAllocationProp prop = {.type = CU_MEM_ALLOCATION_TYPE_PINNED,
        .requestedHandleTypes = CU_MEM_HANDLE_TYPE_POSIX_FILE_DESCRIPTOR,
        .location = {.type = CU_MEM_LOCATION_TYPE_DEVICE, .id = g->device}};
    CUmemAccessDesc access = {.location = prop.location, .flags = CU_MEM_ACCESS_FLAGS_PROT_READWRITE};
    size_t unit = 0;
    if (!OK(g, cuMemGetAllocationGranularity, &unit, &prop, CU_MEM_ALLOC_GRANULARITY_MINIMUM) || !unit) goto fail_current;
    g->bytes = bytes;
    g->capacity = ((bytes + unit - 1) / unit) * unit;
    if (pbo) {
        if (!OK(g, cuMemImportFromShareableHandle, &g->storage, (void *)(uintptr_t)input_fd, prop.requestedHandleTypes)) goto fail_current;
    } else if (!OK(g, cuMemCreate, &g->storage, g->capacity, &prop, 0)) goto fail_current;
    if (!OK(g, cuMemAddressReserve, &g->slot, g->capacity, 0, 0, 0) ||
        !OK(g, cuMemMap, g->slot, g->capacity, 0, g->storage, 0)) goto fail_current;
    g->mapped = true;
    if (!OK(g, cuMemSetAccess, g->slot, g->capacity, &access, 1) ||
        !OK(g, cuStreamCreate, &g->stream, CU_STREAM_NON_BLOCKING)) goto fail_current;
    if (pbo) {
        if (!OK(g, cuGraphicsGLRegisterBuffer, &g->pbo, pbo, CU_GRAPHICS_REGISTER_FLAGS_READ_ONLY)) goto fail_current;
    } else {
        /* Clear the whole export including granularity padding before passing the fd. */
        if (!OK(g, cuMemsetD8, g->slot, 0, g->capacity) ||
            !OK(g, cuStreamSynchronize, NULL) ||
            !OK(g, cuMemExportToShareableHandle, output_fd, g->storage, prop.requestedHandleTypes, 0)) goto fail_current;
    }
    pop(g);
    return g;
fail_current:
    pop(g);
fail:
    plank_capture_gpu_free(g);
    return NULL;
}

struct plank_capture_gpu *plank_capture_gpu_create(size_t bytes, int *fd) {
    return open_slot(bytes, -1, fd, 0);
}
struct plank_capture_gpu *plank_capture_gpu_import(size_t bytes, int fd, unsigned pbo) {
    return fd >= 0 && pbo ? open_slot(bytes, fd, NULL, pbo) : NULL;
}

int plank_capture_gpu_publish(struct plank_capture_gpu *g) {
    if (!OK(g, cuCtxPushCurrent, g->ctx)) return 0;
    bool ok = OK(g, cuGraphicsMapResources, 1, &g->pbo, g->stream);
    if (ok) {
        CUdeviceptr source;
        size_t size;
        ok = OK(g, cuGraphicsResourceGetMappedPointer, &source, &size, g->pbo) &&
             size >= g->bytes && OK(g, cuMemcpyDtoDAsync, g->slot, source, g->bytes, g->stream);
        if (!OK(g, cuGraphicsUnmapResources, 1, &g->pbo, g->stream)) ok = false;
    }
    pop(g);
    return ok;
}

int plank_capture_gpu_ready(struct plank_capture_gpu *g) {
    if (!OK(g, cuCtxPushCurrent, g->ctx)) return -1;
    CUresult result = g->cuStreamQuery(g->stream);
    pop(g);
    return result == CUDA_ERROR_NOT_READY ? 0 : succeeded(result, "cuStreamQuery") ? 1 : -1;
}

uintptr_t plank_capture_gpu_image(struct plank_capture_gpu *g) {
    if (!OK(g, cuCtxPushCurrent, g->ctx)) return 0;
    CUdeviceptr image = 0;
    if (OK(g, cuMemAlloc, &image, g->bytes) &&
        (!OK(g, cuMemsetD8, image, 0, g->bytes) || !OK(g, cuStreamSynchronize, NULL))) {
        g->cuMemFree(image);
        image = 0;
    }
    pop(g);
    return image;
}
void plank_capture_gpu_image_free(struct plank_capture_gpu *g, uintptr_t image) {
    if (image && OK(g, cuCtxPushCurrent, g->ctx)) {
        g->cuMemFree(image);
        pop(g);
    }
}
int plank_capture_gpu_copy(struct plank_capture_gpu *g, uintptr_t image) {
    if (!OK(g, cuCtxPushCurrent, g->ctx)) return 0;
    bool ok = OK(g, cuMemcpyDtoDAsync, image, g->slot, g->bytes, g->stream) &&
              OK(g, cuStreamSynchronize, g->stream);
    pop(g);
    return ok;
}
