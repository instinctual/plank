/* SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef PLANK_TRANSPORT_VIDEO_TIMING_H
#define PLANK_TRANSPORT_VIDEO_TIMING_H
#include <stdint.h>

/* Local diagnostics only. Ages share the successful copy-out instant.
 * Zero sources = no sample. Zero first_age_ns = first stamp unavailable. */
typedef struct PlankTransportVideoTiming {
    uint64_t video_seq;
    uint64_t first_age_ns;
    uint64_t assembled_age_ns;
    uint64_t released_age_ns;
    uint64_t native_age_ns;
    uint64_t sources;
    uint64_t missing;
    uint64_t skipped_total;
    uint64_t unrecovered_total;
    uint64_t retired_total;
    uint64_t router_drops;
    uint64_t native_drops;
} PlankTransportVideoTiming;
#endif
