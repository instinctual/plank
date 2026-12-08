/* SPDX-License-Identifier: GPL-3.0-only */

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "plank_video_details.h"

#define CHECK(condition) do { if (!(condition)) abort(); } while (0)

int main(void) {
    static const uint8_t payload[] = {0x00, 0x00, 0x0f, 0xff, 0x08, 0x6f};
    static const uint8_t expected[] = {
        0x50, 0x4c, 0x45, 0x31, 0x00, 0x04, 0x00, 0x06,
        0x00, 0x00, 0x0f, 0xff, 0x08, 0x6f,
    };
    uint8_t encoded[sizeof(expected)];
    size_t encoded_size = 0;
    PlankTransportEventPacket decoded;

    CHECK(plank_transport_event_encode(
        PLANK_TRANSPORT_EVENT_CURSOR_POSITION, payload, sizeof(payload),
        encoded, sizeof(encoded), &encoded_size) == 0);
    CHECK(encoded_size == sizeof(expected));
    CHECK(memcmp(encoded, expected, sizeof(expected)) == 0);
    CHECK(plank_transport_event_decode(encoded, encoded_size, &decoded) == 0);
    CHECK(decoded.type == PLANK_TRANSPORT_EVENT_CURSOR_POSITION);
    CHECK(decoded.payload_size == sizeof(payload));
    CHECK(memcmp(decoded.payload, payload, sizeof(payload)) == 0);
    CHECK(plank_transport_event_decode(encoded, encoded_size - 1, &decoded) == -1);
    const PlankVideoDetails video = {
        PLANK_VIDEO_MUTTER, PLANK_STAGE_DESKTOP, PLANK_FALLBACK_NONE,
        PLANK_ENCODING_NVENC_HEVC_10_444, 1, PLANK_PASS_SINGLE, PLANK_SWITCH_OFF, 0, 1,
        5120, 2160, 6000, 75000, 4375000
    };
    static const uint8_t golden[] = {
        1,2,2,0,6,1,1,1,0,1,0,0, 0x14,0,0x08,0x70, 0,0,0x17,0x70,
        0,1,0x24,0xf8, 0x00,0x42,0xc1,0xd8
    };
    uint8_t bytes[PLANK_VIDEO_DETAILS_SIZE];
    uint8_t event[PLANK_TRANSPORT_EVENT_HEADER_SIZE + PLANK_VIDEO_DETAILS_SIZE];
    PlankVideoDetails report;
    CHECK(plank_video_details_encode(&video, bytes));
    CHECK(memcmp(bytes, golden, sizeof(golden)) == 0);
    for (unsigned retired = 0; retired < 4; ++retired) {
        bytes[4] = (uint8_t)retired;
        CHECK(!plank_video_details_decode(bytes, sizeof(bytes), &report));
    }
    bytes[4] = video.profile;
    CHECK(plank_transport_event_encode(PLANK_TRANSPORT_EVENT_VIDEO_DETAILS, bytes, sizeof(bytes),
                                      event, sizeof(event), &encoded_size) == 0);
    CHECK(plank_transport_event_decode(event, encoded_size, &decoded) == 0);
    CHECK(decoded.type == PLANK_TRANSPORT_EVENT_VIDEO_DETAILS);
    CHECK(plank_video_details_decode(decoded.payload, decoded.payload_size, &report));
    CHECK(report.vbv_bits == video.vbv_bits && report.target_kbps == video.target_kbps);
    for (size_t n = 0; n < sizeof(bytes); ++n) CHECK(!plank_video_details_decode(bytes, n, &report));
    const uint8_t invalid[][2] = {{0,2},{1,0},{2,3},{3,4},{4,255},{5,8},{6,4},{7,3},{8,17},{9,2},{10,1},{11,1}};
    for (size_t i = 0; i < sizeof(invalid) / sizeof(invalid[0]); ++i) {
        memcpy(bytes, golden, sizeof(bytes));
        bytes[invalid[i][0]] = invalid[i][1];
        CHECK(!plank_video_details_decode(bytes, sizeof(bytes), &report));
    }
    return 0;
}
