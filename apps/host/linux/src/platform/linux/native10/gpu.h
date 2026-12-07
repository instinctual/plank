/** @file Isolated CUDA allocation and GL interoperability for one capture connection. */
#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
struct plank_capture_gpu;
/** Allocate a fresh, zeroed, exportable GPU slot on the Host's encoder GPU (device 0). */
struct plank_capture_gpu *plank_capture_gpu_create(size_t bytes, int *fd);
/** Import just that slot on the compositor's current GL device and register its read PBO. */
struct plank_capture_gpu *plank_capture_gpu_import(size_t bytes, int fd, unsigned pbo);
/** Submit GL to CUDA device-to-device transfer and return without waiting. */
int plank_capture_gpu_publish(struct plank_capture_gpu *gpu);
/** Return 1 when publication is complete, 0 while pending, -1 on failure. */
int plank_capture_gpu_ready(struct plank_capture_gpu *gpu);
/** Create a private zeroed encoder image on the same device as the shared slot. */
uintptr_t plank_capture_gpu_image(struct plank_capture_gpu *gpu);
/** Copy a completed publication into an encoder-owned image before requesting the next. */
int plank_capture_gpu_copy(struct plank_capture_gpu *gpu, uintptr_t image);
/** Release an encoder image under its owning primary CUDA context. */
void plank_capture_gpu_image_free(struct plank_capture_gpu *gpu, uintptr_t image);
/** Close all process-local mappings. The kernel retains the slot until both sides close. */
void plank_capture_gpu_free(struct plank_capture_gpu *gpu);
#ifdef __cplusplus
}
#endif
