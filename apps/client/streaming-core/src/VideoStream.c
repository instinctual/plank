#include "client_stream_internal.h"

// Both desktop renderers own the decoder worker and pull complete frames.
int initializeVideoStream(void) {
    return initializeVideoFrameAssembler();
}

void destroyVideoStream(void) {
    destroyVideoFrameAssembler();
}

void stopVideoStream(void) {
    if (VideoCallbacks.stop) VideoCallbacks.stop();
    stopVideoFrameAssembler();
    if (VideoCallbacks.cleanup) VideoCallbacks.cleanup();
}

int startVideoStream(void* rendererContext, int drFlags) {
    LC_ASSERT(NegotiatedVideoFormat != 0);
    int err = VideoCallbacks.setup ? VideoCallbacks.setup(NegotiatedVideoFormat, StreamConfig.width,
                                    StreamConfig.height, StreamConfig.fps,
                                    rendererContext, drFlags) : 0;
    if (!err && VideoCallbacks.start) VideoCallbacks.start();
    return err;
}
