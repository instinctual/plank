/* SPDX-License-Identifier: GPL-3.0-or-later */
#ifndef PLANK_VIDEO_DETAILS_H
#define PLANK_VIDEO_DETAILS_H

#include "plank_encoding_profiles.h"
#include "plank_transport_event.h"

/* PLE1 type 6, explicitly negotiated. Big-endian, no native struct on wire. */
#define PLANK_VIDEO_DETAILS_VERSION 1
#define PLANK_VIDEO_DETAILS_SIZE 28
enum PlankVideoSource { PLANK_VIDEO_NVFBC = 1, PLANK_VIDEO_MUTTER, PLANK_VIDEO_XSHM, PLANK_VIDEO_SCK };
enum PlankVideoStage { PLANK_STAGE_UNKNOWN, PLANK_STAGE_GREETER, PLANK_STAGE_DESKTOP };
enum PlankVideoFallback { PLANK_FALLBACK_NONE, PLANK_FALLBACK_NVFBC, PLANK_FALLBACK_MUTTER_ABSENT, PLANK_FALLBACK_MUTTER_FRAME };
enum PlankVideoPass { PLANK_PASS_UNKNOWN, PLANK_PASS_SINGLE, PLANK_PASS_QUARTER, PLANK_PASS_FULL };
enum PlankVideoSwitch { PLANK_SWITCH_UNKNOWN, PLANK_SWITCH_OFF, PLANK_SWITCH_ON };
#define PLANK_B_FRAMES_UNKNOWN 255

/* Preset numbers 1..7 identify NVENC P1..P7. x264 uses this one-based list. */
static const char *const plank_video_x264_presets[] = {
    "", "ultrafast", "superfast", "veryfast", "faster", "fast", "medium", "slow", "slower", "veryslow", "placebo"
};
typedef struct PlankVideoDetails {
    uint8_t source, stage, fallback, profile, preset, pass, lookahead, b_frames, full_range;
    uint16_t width, height;
    uint32_t fps_x100, target_kbps, vbv_bits;
} PlankVideoDetails;

static inline int plank_video_details_valid(const PlankVideoDetails *d) {
    if (!d || d->source < PLANK_VIDEO_NVFBC || d->source > PLANK_VIDEO_SCK ||
        d->stage > PLANK_STAGE_DESKTOP || d->fallback > PLANK_FALLBACK_MUTTER_FRAME ||
        d->profile >= PLANK_ENCODING_COUNT || d->pass > PLANK_PASS_FULL ||
        d->lookahead > PLANK_SWITCH_ON || (d->b_frames > 16 && d->b_frames != PLANK_B_FRAMES_UNKNOWN) ||
        d->full_range > 1 || !d->width || !d->height || !d->fps_x100 || d->fps_x100 > 24000 ||
        !d->target_kbps || d->target_kbps > 500000) return 0;
    const int encoder = plank_encoding_profiles[d->profile].encoder;
    if ((encoder == PLANK_ENCODER_APPLE) != (d->source == PLANK_VIDEO_SCK)) return 0;
    if (d->fallback != PLANK_FALLBACK_NONE && d->source != PLANK_VIDEO_XSHM) return 0;
    if (encoder == PLANK_ENCODER_X264)
        return d->preset < sizeof(plank_video_x264_presets) / sizeof(plank_video_x264_presets[0]);
    return d->preset <= (encoder == PLANK_ENCODER_NVENC ? 7 : 0);
}

static inline int plank_video_details_encode(const PlankVideoDetails *d, uint8_t out[PLANK_VIDEO_DETAILS_SIZE]) {
    if (!out || !plank_video_details_valid(d)) return 0;
    out[0] = PLANK_VIDEO_DETAILS_VERSION;
    out[1] = d->source;
    out[2] = d->stage;
    out[3] = d->fallback;
    out[4] = d->profile;
    out[5] = d->preset;
    out[6] = d->pass;
    out[7] = d->lookahead;
    out[8] = d->b_frames;
    out[9] = d->full_range;
    out[10] = out[11] = 0;
    plank_transport_event_write_u16(out + 12, d->width);
    plank_transport_event_write_u16(out + 14, d->height);
    plank_transport_event_write_u32(out + 16, d->fps_x100);
    plank_transport_event_write_u32(out + 20, d->target_kbps);
    plank_transport_event_write_u32(out + 24, d->vbv_bits);
    return 1;
}

static inline int plank_video_details_decode(const uint8_t *p, size_t n, PlankVideoDetails *out) {
    if (!p || !out || n != PLANK_VIDEO_DETAILS_SIZE || p[0] != PLANK_VIDEO_DETAILS_VERSION ||
        p[10] || p[11]) return 0;
    const PlankVideoDetails d = {
        p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9],
        plank_transport_event_read_u16(p + 12), plank_transport_event_read_u16(p + 14),
        plank_transport_event_read_u32(p + 16), plank_transport_event_read_u32(p + 20),
        plank_transport_event_read_u32(p + 24)
    };
    if (!plank_video_details_valid(&d)) return 0;
    *out = d;
    return 1;
}
#endif
