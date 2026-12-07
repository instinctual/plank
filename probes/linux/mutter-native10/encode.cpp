#include "encode.h"
#include <dlfcn.h>
#include <fstream>
#include <stdexcept>
#include <string>

namespace {
void check_cuda(CUresult status, const char *action) {
    if (status == CUDA_SUCCESS) return;
    const char *description = nullptr;
    cuGetErrorString(status, &description);
    throw std::runtime_error(std::string(action) + ": " + (description ? description : "CUDA error"));
}
void check_nv(NVENCSTATUS status, const char *action) {
    if (status != NV_ENC_SUCCESS) throw std::runtime_error(std::string(action) + ": NVENC " + std::to_string(status));
}
}

void ProbeEncoder::open(CUcontext context, const char *cubin, int w, int h) {
    width = w; height = h;
    check_cuda(cuModuleLoad(&module, cubin), "load released Host CUDA module");
    check_cuda(cuModuleGetFunction(&pack, module,
        "_ZN4cuda31XRGB10_to_identity_YUV444_10bitEPKhjiiPhS2_S2_jii"), "find released Host identity kernel");
    check_cuda(cuStreamCreate(&stream, CU_STREAM_NON_BLOCKING), "create packing stream");
    check_cuda(cuMemAllocPitch(&planes, &pitch, size_t(width)*2, size_t(height)*3, 16), "allocate planar RGB10");
    library = dlopen("libnvidia-encode.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!library) throw std::runtime_error("NVENC library unavailable");
    using Create = NVENCSTATUS (NVENCAPI *)(NV_ENCODE_API_FUNCTION_LIST *);
    auto create = reinterpret_cast<Create>(dlsym(library, "NvEncodeAPICreateInstance"));
    if (!create) throw std::runtime_error("NVENC API unavailable");
    api.version = NV_ENCODE_API_FUNCTION_LIST_VER;
    check_nv(create(&api), "load NVENC");
    NV_ENC_OPEN_ENCODE_SESSION_EX_PARAMS open{};
    open.version = NV_ENC_OPEN_ENCODE_SESSION_EX_PARAMS_VER;
    open.deviceType = NV_ENC_DEVICE_TYPE_CUDA; open.device = context; open.apiVersion = NVENCAPI_VERSION;
    check_nv(api.nvEncOpenEncodeSessionEx(&open, &session), "open encoding session");
    NV_ENC_PRESET_CONFIG preset{};
    preset.version = NV_ENC_PRESET_CONFIG_VER;
    preset.presetCfg.version = NV_ENC_CONFIG_VER;
    check_nv(api.nvEncGetEncodePresetConfigEx(session, NV_ENC_CODEC_HEVC_GUID, NV_ENC_PRESET_P1_GUID,
             NV_ENC_TUNING_INFO_LOW_LATENCY, &preset), "get HEVC preset");
    auto &config = preset.presetCfg;
    config.profileGUID = NV_ENC_HEVC_PROFILE_FREXT_GUID;
    config.gopLength = NVENC_INFINITE_GOPLENGTH;
    config.frameIntervalP = 1;
    config.rcParams.rateControlMode = NV_ENC_PARAMS_RC_CBR;
    config.rcParams.averageBitRate = config.rcParams.maxBitRate = 150000000;
    config.rcParams.vbvBufferSize = config.rcParams.vbvInitialDelay = config.rcParams.averageBitRate / 60;
    config.rcParams.enableLookahead = 0;
    config.rcParams.zeroReorderDelay = 1;
    auto &hevc = config.encodeCodecConfig.hevcConfig;
    hevc.inputBitDepth = hevc.outputBitDepth = NV_ENC_BIT_DEPTH_10;
    hevc.chromaFormatIDC = 3;
    hevc.idrPeriod = NVENC_INFINITE_GOPLENGTH;
    hevc.repeatSPSPPS = 1;
    auto &vui = hevc.hevcVUIParameters;
    vui.videoSignalTypePresentFlag = vui.videoFullRangeFlag = vui.colourDescriptionPresentFlag = 1;
    vui.videoFormat = NV_ENC_VUI_VIDEO_FORMAT_COMPONENT;
    vui.colourPrimaries = NV_ENC_VUI_COLOR_PRIMARIES_BT709;
    vui.transferCharacteristics = NV_ENC_VUI_TRANSFER_CHARACTERISTIC_SRGB;
    vui.colourMatrix = NV_ENC_VUI_MATRIX_COEFFS_RGB;
    NV_ENC_INITIALIZE_PARAMS init{};
    init.version = NV_ENC_INITIALIZE_PARAMS_VER;
    init.encodeGUID = NV_ENC_CODEC_HEVC_GUID; init.presetGUID = NV_ENC_PRESET_P1_GUID;
    init.tuningInfo = NV_ENC_TUNING_INFO_LOW_LATENCY;
    init.encodeWidth = init.darWidth = w; init.encodeHeight = init.darHeight = h;
    init.frameRateNum = 60; init.frameRateDen = 1; init.enablePTD = 1; init.encodeConfig = &config;
    check_nv(api.nvEncInitializeEncoder(session, &init), "initialize HEVC Rext");
    NV_ENC_REGISTER_RESOURCE reg{};
    reg.version = NV_ENC_REGISTER_RESOURCE_VER;
    reg.resourceType = NV_ENC_INPUT_RESOURCE_TYPE_CUDADEVICEPTR;
    reg.resourceToRegister = reinterpret_cast<void *>(planes);
    reg.width = width; reg.height = height; reg.pitch = pitch;
    reg.bufferFormat = NV_ENC_BUFFER_FORMAT_YUV444_10BIT; reg.bufferUsage = NV_ENC_INPUT_IMAGE;
    check_nv(api.nvEncRegisterResource(session, &reg), "register planar RGB10");
    registered = reg.registeredResource;
    NV_ENC_CREATE_BITSTREAM_BUFFER output{};
    output.version = NV_ENC_CREATE_BITSTREAM_BUFFER_VER;
    check_nv(api.nvEncCreateBitstreamBuffer(session, &output), "create bitstream");
    bitstream = output.bitstreamBuffer;
}

void ProbeEncoder::submit(CUdeviceptr packed, unsigned sequence) {
    unsigned src_pitch = width*4, dst_pitch = static_cast<unsigned>(pitch);
    CUdeviceptr green = planes, blue = green + pitch*height, red = blue + pitch*height;
    void *params[] = {&packed, &src_pitch, &width, &height, &green, &blue, &red, &dst_pitch, &width, &height};
    check_cuda(cuLaunchKernel(pack, (width+15)/16, (height+15)/16, 1, 16, 16, 1, 0, stream, params, nullptr),
               "run released RGB10 identity kernel");
    check_cuda(cuStreamSynchronize(stream), "complete NVENC input");
    NV_ENC_MAP_INPUT_RESOURCE map{};
    map.version = NV_ENC_MAP_INPUT_RESOURCE_VER; map.registeredResource = registered;
    check_nv(api.nvEncMapInputResource(session, &map), "map input");
    mapped = map.mappedResource;
    NV_ENC_PIC_PARAMS picture{};
    picture.version = NV_ENC_PIC_PARAMS_VER;
    picture.inputBuffer = mapped; picture.inputWidth = width; picture.inputHeight = height;
    picture.bufferFmt = NV_ENC_BUFFER_FORMAT_YUV444_10BIT;
    picture.pictureStruct = NV_ENC_PIC_STRUCT_FRAME; picture.inputTimeStamp = sequence;
    picture.outputBitstream = bitstream;
    check_nv(api.nvEncEncodePicture(session, &picture), "submit picture");
}

void ProbeEncoder::drain(const char *first_picture_path) {
    NV_ENC_LOCK_BITSTREAM lock{};
    lock.version = NV_ENC_LOCK_BITSTREAM_VER; lock.outputBitstream = bitstream;
    check_nv(api.nvEncLockBitstream(session, &lock), "collect coded picture");
    locked = true;
    if (!lock.bitstreamSizeInBytes) throw std::runtime_error("empty HEVC picture");
    if (!bytes && first_picture_path) {
        std::ofstream sample(first_picture_path, std::ios::binary);
        sample.write(static_cast<const char *>(lock.bitstreamBufferPtr), lock.bitstreamSizeInBytes);
        sample.close();
        if (!sample) throw std::runtime_error("could not write synthetic HEVC sample");
    }
    bytes += lock.bitstreamSizeInBytes;
    check_nv(api.nvEncUnlockBitstream(session, bitstream), "release coded picture"); locked = false;
    check_nv(api.nvEncUnmapInputResource(session, mapped), "release input"); mapped = nullptr;
}

ProbeEncoder::~ProbeEncoder() {
    if (locked) api.nvEncUnlockBitstream(session, bitstream);
    if (mapped) api.nvEncUnmapInputResource(session, mapped);
    if (bitstream) api.nvEncDestroyBitstreamBuffer(session, bitstream);
    if (registered) api.nvEncUnregisterResource(session, registered);
    if (session) api.nvEncDestroyEncoder(session);
    if (library) dlclose(library);
    if (planes) cuMemFree(planes);
    if (stream) cuStreamDestroy(stream);
    if (module) cuModuleUnload(module);
}
