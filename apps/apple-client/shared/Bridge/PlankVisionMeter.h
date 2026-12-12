// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct PlankVisionMeter PlankVisionMeter;
typedef struct {
    double mbps, decoded_fps, presented_fps;
    float loss_before, loss_after;
} PlankVisionRates;

// One meter per stream, used exclusively by the video receive task.
// A negative measurement means unavailable.
PlankVisionMeter *plank_vision_meter_create(uint64_t now_ns, uint64_t presented);
void plank_vision_meter_destroy(PlankVisionMeter *meter);
PlankVisionRates plank_vision_meter_sample(PlankVisionMeter *meter, uint64_t now_ns,
    uint64_t bytes, uint64_t decoded, uint64_t presented,
    uint64_t symbols, uint64_t missing, uint64_t unrecovered);

#ifdef __cplusplus
}
#endif
