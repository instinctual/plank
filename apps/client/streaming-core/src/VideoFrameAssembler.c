// PLANK native complete-frame receiver, derived from Moonlight common-C.
#include "client_stream_internal.h"
#include <stdatomic.h>

struct _PLANK_VIDEO_BUFFER {
    atomic_uint references;
    atomic_bool submitted;
    int capacity, length;
    QUEUED_DECODE_UNIT queued;
    LENTRY entries[4]; // VPS (HEVC), SPS, PPS and picture, all views into data.
    unsigned char data[];
};

// The sole receive thread owns these references until it joins at teardown.
// A decoder can release its own reference on any thread, even after teardown.
// Never wait for a slot, and never retain an oversized keyframe in this cache.
static PLANK_VIDEO_BUFFER* reusable[4];
static LINKED_BLOCKING_QUEUE decodeUnitQueue;
static uint32_t nextFrameNumber;
static bool waitingForIdrFrame;
// Order decoder refresh/flush against final frame admission. No device, network
// or decoder calls are made under this lock.
static pthread_mutex_t admission = PTHREAD_MUTEX_INITIALIZER;

PLANK_VIDEO_BUFFER* LiAllocateVideoBuffer(int capacity) {
    if (capacity <= 0 || capacity > PLANK_VIDEO_BUFFER_LIMIT) return NULL;
    PLANK_VIDEO_BUFFER** available = NULL;
    if (capacity == PLANK_VIDEO_RECEIVE_CAPACITY) {
        for (size_t i = 0; i < sizeof(reusable) / sizeof(reusable[0]); ++i) {
            PLANK_VIDEO_BUFFER* slot = reusable[i];
            if (!slot) {
                available = &reusable[i];
                break;
            }
            // A lone cache reference cannot be acquired by a new reader.
            if (atomic_load_explicit(&slot->references, memory_order_acquire) == 1) {
                atomic_store_explicit(&slot->submitted, false, memory_order_relaxed);
                LiRetainVideoBuffer(slot);
                return slot;
            }
        }
    }
    PLANK_VIDEO_BUFFER* buffer = malloc(sizeof(*buffer) + (size_t)capacity + PLANK_VIDEO_BUFFER_PADDING);
    if (!buffer) return NULL;
    atomic_init(&buffer->references, available ? 2 : 1);
    atomic_init(&buffer->submitted, false);
    buffer->capacity = capacity;
    if (available) *available = buffer;
    return buffer;
}

unsigned char* LiVideoBufferData(PLANK_VIDEO_BUFFER* buffer) { return buffer ? buffer->data : NULL; }

void LiRetainVideoBuffer(PLANK_VIDEO_BUFFER* buffer) {
    if (buffer) atomic_fetch_add_explicit(&buffer->references, 1, memory_order_relaxed);
}

void LiReleaseVideoBuffer(PLANK_VIDEO_BUFFER* buffer) {
    if (buffer && atomic_fetch_sub_explicit(&buffer->references, 1, memory_order_acq_rel) == 1) free(buffer);
}

const unsigned char* LiVideoFrameData(const DECODE_UNIT* unit) {
    if (!unit || !unit->frameBuffer || !unit->bufferList) return NULL;
    const char* start = unit->bufferList->data;
    const char* next = start;
    for (PLENTRY entry = unit->bufferList; entry; entry = entry->next) {
        if (entry->data != next) return NULL;
        next += entry->length;
    }
    return next == (const char*)unit->frameBuffer->data + unit->frameBuffer->length &&
        next - start == unit->fullLength ? (const unsigned char*)start : NULL;
}

int initializeVideoFrameAssembler(void) {
    nextFrameNumber = 1;
    waitingForIdrFrame = true;
    return LbqInitializeLinkedBlockingQueue(&decodeUnitQueue, 15);
}

static void releaseFrames(PLINKED_BLOCKING_QUEUE_ENTRY entry) {
    while (entry) {
        PLINKED_BLOCKING_QUEUE_ENTRY next = entry->flink;
        PQUEUED_DECODE_UNIT queued = entry->data;
        LiReleaseVideoBuffer(queued->decodeUnit.frameBuffer);
        entry = next;
    }
}

void stopVideoFrameAssembler(void) {
    LbqSignalQueueShutdown(&decodeUnitQueue);
}

void destroyVideoFrameAssembler(void) {
    releaseFrames(LbqDestroyLinkedBlockingQueue(&decodeUnitQueue));
    for (size_t i = 0; i < sizeof(reusable) / sizeof(reusable[0]); ++i) {
        LiReleaseVideoBuffer(reusable[i]);
        reusable[i] = NULL;
    }
}

static bool takeFrame(VIDEO_FRAME_HANDLE* handle, PDECODE_UNIT* unit, bool wait) {
    void* data;
    int result = wait ? LbqWaitForQueueElement(&decodeUnitQueue, &data)
                      : LbqPollQueueElement(&decodeUnitQueue, &data);
    if (result != LBQ_SUCCESS) return false;
    *handle = data;
    *unit = &((PQUEUED_DECODE_UNIT)data)->decodeUnit;
    return true;
}

bool LiWaitForNextVideoFrame(VIDEO_FRAME_HANDLE* handle, PDECODE_UNIT* unit) {
    return takeFrame(handle, unit, true);
}

bool LiPollNextVideoFrame(VIDEO_FRAME_HANDLE* handle, PDECODE_UNIT* unit) {
    return takeFrame(handle, unit, false);
}

void LiWakeWaitForVideoFrame(void) {
    LbqSignalQueueUserWake(&decodeUnitQueue);
}

void LiCompleteVideoFrame(VIDEO_FRAME_HANDLE handle, int status) {
    PQUEUED_DECODE_UNIT queued = handle;
    if (status == DR_NEED_IDR) {
        pthread_mutex_lock(&admission);
        waitingForIdrFrame = true;
        PLINKED_BLOCKING_QUEUE_ENTRY stale = LbqFlushQueueItems(&decodeUnitQueue);
        pthread_mutex_unlock(&admission);
        releaseFrames(stale);
        LiRequestIdrFrame();
    }
    LiReleaseVideoBuffer(queued->decodeUnit.frameBuffer);
}

// Find a 3- or 4-byte Annex B start code with at least one NAL header byte.
static int nextNal(const unsigned char* data, int pos, int end, int* header) {
    while (pos + 3 < end) {
        if (!data[pos] && !data[pos + 1]) {
            if (data[pos + 2] == 1) {
                *header = pos + 3;
                return pos;
            }
            if (pos + 4 < end && !data[pos + 2] && data[pos + 3] == 1) {
                *header = pos + 4;
                return pos;
            }
        }
        ++pos;
    }
    return end;
}

static bool keyFrameViews(PLANK_VIDEO_BUFFER* frame, bool hevc) {
    static const unsigned avcSets[] = {7, 8};
    static const unsigned hevcSets[] = {32, 33, 34};
    static const int types[] = {BUFFER_TYPE_VPS, BUFFER_TYPE_SPS, BUFFER_TYPE_PPS};
    const unsigned* expected = hevc ? hevcSets : avcSets;
    const int count = hevc ? 3 : 2;
    const int end = frame->length;
    int header = 0, index = 0, retained = 0;
    int start = nextNal(frame->data, 0, end, &header);
    while (start < end) {
        unsigned type = hevc ? (frame->data[header] >> 1) & 63 : frame->data[header] & 31;
        if (hevc ? (type == 35 || type == 39) : (type == 9 || type == 6)) {
            start = nextNal(frame->data, header + 1, end, &header);
            continue;
        }
        LENTRY* view = &frame->entries[index];
        view->data = (char*)&frame->data[start];
        if (index == count) {
            if (hevc ? (type < 16 || type > 21) : type != 5) return false;
            // KyProto already delivered a complete access unit. All remaining
            // slices belong to this picture. Do not scan the encoded payload.
            view->bufferType = BUFFER_TYPE_PICDATA;
            view->length = end - start;
            view->next = NULL;
            frame->queued.decodeUnit.fullLength = retained + view->length;
            return true;
        }
        if (type != expected[index]) return false;
        int next = nextNal(frame->data, header + 1, end, &header);
        view->bufferType = types[3 - count + index];
        view->length = next - start;
        retained += view->length;
        view->next = &frame->entries[++index];
        start = next;
    }
    return false;
}

int LiSubmitPlankVideoFrame(PLANK_VIDEO_BUFFER* buffer, int frameLength,
                            uint32_t frameNumber, uint32_t flags,
                            uint64_t pts90Khz, uint16_t hostProcessingLatency) {
    if (!buffer || frameLength <= 0 || frameLength > buffer->capacity ||
            (flags & ~PLANK_VIDEO_FRAME_FLAG_KEY) ||
            !(NegotiatedVideoFormat & (VIDEO_FORMAT_MASK_H264 | VIDEO_FORMAT_MASK_H265))) return -1;
    if (atomic_exchange(&buffer->submitted, true)) return -1;
    if (frameNumber < nextFrameNumber) return 1;

    bool key = (flags & PLANK_VIDEO_FRAME_FLAG_KEY) != 0;
    bool gap = frameNumber > nextFrameNumber;
    buffer->length = frameLength;
    memset(buffer->data + frameLength, 0, PLANK_VIDEO_BUFFER_PADDING);
    PQUEUED_DECODE_UNIT queued = &buffer->queued;
    PDECODE_UNIT unit = &queued->decodeUnit;
    *unit = (DECODE_UNIT) {
        .frameBuffer = buffer, .bufferList = buffer->entries, .fullLength = frameLength,
        .frameType = key ? FRAME_TYPE_IDR : FRAME_TYPE_PFRAME, .frameNumber = (int)frameNumber,
        .frameHostProcessingLatency = hostProcessingLatency, .receiveTimeUs = PltGetMicroseconds(),
        .presentationTimeUs = (pts90Khz / 90000) * 1000000 + (pts90Khz % 90000) * 1000000 / 90000,
        .colorspace = (uint8_t)StreamConfig.colorSpace
    };
    bool valid = true;
    if (key) {
        valid = keyFrameViews(buffer, (NegotiatedVideoFormat & VIDEO_FORMAT_MASK_H265) != 0);
    } else {
        buffer->entries[0] = (LENTRY) {
            .data = (char*)buffer->data, .length = frameLength, .bufferType = BUFFER_TYPE_PICDATA
        };
    }

    pthread_mutex_lock(&admission);
    if (valid) nextFrameNumber = frameNumber + 1;
    if (gap || !valid) waitingForIdrFrame = true;
    if (!valid || (waitingForIdrFrame && !key)) {
        pthread_mutex_unlock(&admission);
        // A valid keyframe already repairs a gap. The caller requests recovery
        // on malformed input, so only schedule a request for a missing delta.
        if (gap && !key) LiRequestIdrFrame();
        return valid ? 1 : -1;
    }
    waitingForIdrFrame = false;
    LiRetainVideoBuffer(buffer);
    unit->enqueueTimeUs = PltGetMicroseconds();
    int result = LbqOfferQueueItem(&decodeUnitQueue, queued, &queued->entry);
    PLINKED_BLOCKING_QUEUE_ENTRY stale = NULL;
    if (result == LBQ_BOUND_EXCEEDED) {
        waitingForIdrFrame = true;
        stale = LbqFlushQueueItems(&decodeUnitQueue);
    }
    pthread_mutex_unlock(&admission);
    if (result != LBQ_SUCCESS) {
        LiReleaseVideoBuffer(buffer);
        releaseFrames(stale);
        if (result == LBQ_BOUND_EXCEEDED) LiRequestIdrFrame();
    } else {
        connectionReceivedCompleteFrame();
    }
    return 0;
}

int LiGetPendingVideoFrames(void) {
    return LbqGetItemCount(&decodeUnitQueue);
}
