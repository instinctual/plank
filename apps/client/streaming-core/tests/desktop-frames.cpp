// Exercise the access units used for the five shipping decoder probes.
extern "C" {
#include "client_stream_internal.h"
}
#include "../../app/streaming/video/ffmpeg-testframes.h"
#define AV_INPUT_BUFFER_PADDING_SIZE PLANK_VIDEO_BUFFER_PADDING
#include "../../app/streaming/video/applevideo-test-frame.h"

#define CHECK(x) do { if (!(x)) { fprintf(stderr, "frame test failed at %d\n", __LINE__); exit(1); } } while (0)

static void verify(int format, const uint8_t* source, int length, bool contiguous) {
    NegotiatedVideoFormat = format;
    CHECK(!initializeVideoFrameAssembler());
    auto* frame = LiAllocateVideoBuffer(PLANK_VIDEO_RECEIVE_CAPACITY);
    CHECK(frame && length <= PLANK_VIDEO_RECEIVE_CAPACITY);
    auto* data = LiVideoBufferData(frame);
    memcpy(data, source, length);
    CHECK(!LiSubmitPlankVideoFrame(frame, length, 1, PLANK_VIDEO_FRAME_FLAG_KEY, 90000, 110));
    LiReleaseVideoBuffer(frame);

    VIDEO_FRAME_HANDLE handle;
    PDECODE_UNIT unit;
    CHECK(LiPollNextVideoFrame(&handle, &unit));
    CHECK(unit->frameType == FRAME_TYPE_IDR && unit->presentationTimeUs == 1000000);
    CHECK((LiVideoFrameData(unit) != nullptr) == contiguous);
    const int types[] = {BUFFER_TYPE_VPS, BUFFER_TYPE_SPS, BUFFER_TYPE_PPS, BUFFER_TYPE_PICDATA};
    int index = format & VIDEO_FORMAT_MASK_H265 ? 0 : 1;
    int total = 0;
    const uint8_t* end = data;
    for (auto* entry = unit->bufferList; entry; entry = entry->next) {
        CHECK(index < 4 && entry->bufferType == types[index++]);
        auto* start = reinterpret_cast<const uint8_t*>(entry->data);
        CHECK(start >= end && start < data + length);
        CHECK(entry->length > 0 && entry->length <= data + length - start);
        CHECK(!memcmp(start, source + (start - data), entry->length));
        total += entry->length;
        end = start + entry->length;
    }
    CHECK(index == 4 && total == unit->fullLength && end == data + length);
    for (int i = 0; i < PLANK_VIDEO_BUFFER_PADDING; ++i) CHECK(!end[i]);
    LiCompleteVideoFrame(handle, DR_OK);
    stopVideoFrameAssembler();
    destroyVideoFrameAssembler();
}

int main() {
    using namespace PlankDecoderTestFrames;
    CHECK(!initializePlatform());
    verify(VIDEO_FORMAT_H264_HIGH8_444, k_h264High_444TestFrame, sizeof(k_h264High_444TestFrame), true);
    verify(VIDEO_FORMAT_H265_REXT8_444, k_HEVCRExt8_444IdentityGbrTestFrame, sizeof(k_HEVCRExt8_444IdentityGbrTestFrame), true);
    verify(VIDEO_FORMAT_H265_REXT10_444, k_HEVCRExt10_444IdentityGbrTestFrame, sizeof(k_HEVCRExt10_444IdentityGbrTestFrame), true);
    // The Apple samples contain SEI between parameter sets. The decoder
    // assembles their discontiguous views rather than handing FFmpeg a gap.
    verify(VIDEO_FORMAT_H265_REXT10_444, k_AppleHEVCRext10TestFrame, k_AppleHEVCRext10TestFrameSize, false);
    verify(VIDEO_FORMAT_H265_MAIN10, k_AppleHEVCMain10TestFrame, k_AppleHEVCMain10TestFrameSize, false);
    cleanupPlatform();
    puts("Desktop frame assembly: all five profile fixtures passed");
}
