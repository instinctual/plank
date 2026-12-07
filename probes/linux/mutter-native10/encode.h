#pragma once

#include <cuda.h>
#include <ffnvcodec/nvEncodeAPI.h>
#include <cstdint>

/* Qualification consumer. Loads the unmodified RGB10 kernel extracted from the Host. */
class ProbeEncoder {
public:
    void open(CUcontext context, const char *cubin, int width, int height);
    void submit(CUdeviceptr packed, unsigned sequence);
    void drain(const char *first_picture_path);
    ~ProbeEncoder();
    uint64_t bytes = 0;
private:
    void *library = nullptr, *session = nullptr;
    CUmodule module = nullptr;
    CUfunction pack = nullptr;
    CUstream stream = nullptr;
    CUdeviceptr planes = 0;
    size_t pitch = 0;
    int width = 0, height = 0;
    NV_ENCODE_API_FUNCTION_LIST api{};
    NV_ENC_REGISTERED_PTR registered = nullptr;
    NV_ENC_INPUT_PTR mapped = nullptr;
    NV_ENC_OUTPUT_PTR bitstream = nullptr;
    bool locked = false;
};
