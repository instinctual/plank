// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Static Annex B test access unit from the same profile catalog as the desktop.
const uint8_t *plank_vision_video_sample(const char *capture, const char *mode,
                                         int format, size_t *length);

#ifdef __cplusplus
}
#endif
