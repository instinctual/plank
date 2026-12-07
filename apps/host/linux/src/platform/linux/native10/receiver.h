/** @file Synchronous Host side of the single-outstanding-frame protocol. */
#pragma once
#include "wire.h"
#include "gpu.h"
#ifdef __cplusplus
extern "C" {
#endif

struct plank_capture_receiver {
    int peer;
    uint32_t sequence;
    int64_t captured_us;
    struct plank_capture_gpu *gpu;
};
/** Attach to one authenticated desktop. Return zero when the extension is absent,
 * negative on handoff failure, or one after a real first frame. */
int plank_capture_receiver_open(struct plank_capture_receiver *r, uid_t uid, const char *display,
                               struct plank_capture_record geometry);
/** Obtain the next complete frame with a bounded response deadline. Caller serializes requests. */
bool plank_capture_receiver_next(struct plank_capture_receiver *r);
/** Close the socket, leaving GPU release to the owner of the image pool. */
void plank_capture_receiver_disconnect(struct plank_capture_receiver *r);
#ifdef __cplusplus
}
#endif
