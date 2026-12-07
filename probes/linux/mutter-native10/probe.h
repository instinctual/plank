#pragma once

#include <stdint.h>

/* Private, inherited SOCK_SEQPACKET. Both ends come from the same test build. */
enum { PROBE_HELLO = 1, PROBE_FRAME, PROBE_RELEASE, PROBE_FINISH };
typedef struct {
    uint32_t type;
    uint32_t sequence;
    int64_t capture_us;
    int64_t submitted_us;
    uint32_t previous_lease_skips;
} ProbeMessage;

#ifdef PLANK_PROBE_CUDA
#include <cuda.h>
typedef struct {
    uint32_t type;
    CUuuid uuid;
    CUipcMemHandle memory;
    CUipcEventHandle ready;
} ProbeHello;
#endif
