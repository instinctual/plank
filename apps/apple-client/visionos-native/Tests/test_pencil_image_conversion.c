// SPDX-License-Identifier: GPL-3.0-or-later
#include "PlankPencilImageConversion.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static unsigned checks;
static void check(int condition) { ++checks; assert(condition); }
static void word(uint8_t *p, uint16_t value) { p[0] = (uint8_t)value; p[1] = (uint8_t)(value >> 8); }

static void padded_little_endian_gbr(void) {
    uint8_t green_storage[11], br_storage[19], destination[16];
    memset(green_storage, 165, sizeof green_storage); memset(br_storage, 165, sizeof br_storage);
    uint8_t *green = green_storage + 1, *br = br_storage + 1; // Deliberately unaligned bases and strides.
    const uint16_t g[] = {32736,0,16448,65472}, b[] = {64,65535,49216,32736}, r[] = {65472,16448,0,65535};
    for (unsigned y = 0; y < 2; ++y) for (unsigned x = 0; x < 2; ++x) {
        const unsigned p = y * 2 + x;
        word(green + y * 5 + x * 2, g[p]);
        word(br + y * 9 + x * 4, b[p]); word(br + y * 9 + x * 4 + 2, r[p]);
    }
    const uint8_t expected[] = {0,128,255,255, 255,0,64,255, 192,64,0,255, 128,255,255,255};
    check(plank_pencil_image_convert(0, 0, 0, green, 10, 5, br, 18, 9, 2, 2, destination, sizeof destination, 2, 2));
    // 32736 retains lower word bits and rounds 127.5 to128; silently masking
    // would instead produce127. High words saturate before interpolation.
    check(memcmp(destination, expected, sizeof expected) == 0);
    check(green_storage[0] == 165 && green[4] == 165 && green[9] == 165);
    check(br_storage[0] == 165 && br[8] == 165 && br[17] == 165);
    uint8_t average[4];
    const uint8_t expected_average[] = {144,112,144,255};
    check(plank_pencil_image_convert(0, 0, 0, green, 10, 5, br, 18, 9, 2, 2, average, sizeof average, 1, 1));
    check(memcmp(average, expected_average, sizeof average) == 0);
}

static void invalid_storage(void) {
    uint8_t source[16] = {0}, green[8] = {0}, destination[16];
    memset(destination, 107, sizeof destination);
#define GBR(G,GL,GS,BR,BL,BS,SW,SH,D,DL,DW,DH) check(!plank_pencil_image_convert(0, 0, 0, G,GL,GS,BR,BL,BS,SW,SH,D,DL,DW,DH))
    GBR(NULL,8,4,source,16,8,2,2,destination,16,2,2);
    GBR(green,8,4,NULL,16,8,2,2,destination,16,2,2);
    GBR(green,8,4,source,16,8,2,2,NULL,16,2,2);
    GBR(green,7,4,source,16,8,2,2,destination,16,2,2);
    GBR(green,8,3,source,16,8,2,2,destination,16,2,2);
    GBR(green,8,4,source,15,8,2,2,destination,16,2,2);
    GBR(green,8,4,source,16,7,2,2,destination,16,2,2);
    GBR(green,8,4,source,16,8,2,2,destination,15,2,2);
    GBR(green,SIZE_MAX,SIZE_MAX,source,SIZE_MAX,SIZE_MAX,2,2,destination,16,2,2);
    GBR(green,SIZE_MAX,134217730,source,SIZE_MAX,134217732,2,1,destination,16,2,1);
    GBR(green,8,4,source,16,8,2,2,destination,16,0,2);
    GBR(green,8,4,source,16,8,0,2,destination,16,2,2);
    GBR(green,8,4,source,16,8,2,0,destination,16,2,2);
    GBR(green,8,4,source,16,8,2,2,destination,16,2,0);
    GBR(green,8,4,source,16,8,2,2,destination,16,3,2);
    GBR(green,8,4,source,16,8,2,2,destination,16,2,3);
    GBR(green,SIZE_MAX,32770,source,SIZE_MAX,65540,16385,1,destination,16,2,1);
    GBR(green,SIZE_MAX,32768,source,SIZE_MAX,65536,16384,2049,destination,16,2,1);
    GBR(green,SIZE_MAX,3842,source,SIZE_MAX,7684,1921,1,destination,SIZE_MAX,1921,1);
#undef GBR
    for (unsigned i = 0; i < sizeof destination; ++i) check(destination[i] == 107);
}

static void color_bars(void) {
    // Full-range 10-bit Y, Cb, Cr and the expected B, G, R bytes.
    const unsigned bars[][6] = {{0,512,512,0,0,0}, {1023,512,512,255,255,255},
        {217,395,1023,0,0,255}, {732,118,47,0,255,0}, {74,1023,465,255,0,0},
        {512,512,512,128,128,128}};
    for (size_t i = 0; i < sizeof bars / sizeof *bars; i++) {
        uint8_t y[2], uv[4], out[4];
        word(y, bars[i][0] << 6); word(uv, bars[i][1] << 6); word(uv + 2, bars[i][2] << 6);
        check(plank_pencil_image_convert(1, 0, 0, y, 2, 2, uv, 4, 4, 1, 1, out, 4, 1, 1));
        for (unsigned j = 0; j < 3; j++) {
            int delta = (int)out[j] - (int)bars[i][3 + j];
            check(delta >= -1 && delta <= 1);
        }
        check(out[3] == 255);
    }
}

static void alternate_profiles(void) {
    uint8_t y[8] = {10, 20, 30, 40}, uv[8] = {100, 110, 120, 130, 140, 150, 160, 170}, out[16];
    check(plank_pencil_image_convert(0, 1, 0, y, 4, 2, uv, 8, 4, 2, 2, out, 16, 2, 2));
    const uint8_t bgra[] = {100,10,110,255,120,20,130,255,140,30,150,255,160,40,170,255};
    check(memcmp(out, bgra, 16) == 0);
    for (size_t i = 0; i < 4; ++i) word(y + 2*i, 217 << 6);
    word(uv, 395 << 6); word(uv + 2, 1023 << 6);
    check(plank_pencil_image_convert(1, 0, 1, y, 8, 4, uv, 4, 4, 2, 2, out, 16, 2, 2));
    for (size_t i = 0; i < 16; i += 4)
        check(out[i] <= 1 && out[i+1] <= 1 && out[i+2] >= 254 && out[i+3] == 255);
    check(!plank_pencil_image_convert(1, 0, 1, y, 8, 4, uv, 3, 4, 2, 2, out, 16, 2, 2));
    check(!plank_pencil_image_convert(0, 1, 1, y, 8, 4, uv, 4, 4, 2, 2, out, 16, 2, 2));
}

int main(void) {
    alternate_profiles();
    color_bars();
    padded_little_endian_gbr(); invalid_storage();
    printf("Pencil image native conversion: %u checks passed\n", checks);
    return 0;
}
