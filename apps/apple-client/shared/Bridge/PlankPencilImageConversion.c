// SPDX-License-Identifier: GPL-3.0-or-later
#include "PlankPencilImageConversion.h"
#include <math.h>

enum { maximum_source_dimension = 16384, maximum_destination_dimension = 1920 };
static const size_t maximum_source_pixels = 33554432;
static const size_t maximum_source_storage = 256 * 1024 * 1024;

static int dimensions_valid(uint32_t sw, uint32_t sh, uint32_t dw, uint32_t dh) {
    return sw > 0 && sh > 0 && sw <= maximum_source_dimension && sh <= maximum_source_dimension &&
        (size_t)sw <= maximum_source_pixels / sh && dw > 0 && dh > 0 &&
        dw <= maximum_destination_dimension && dh <= maximum_destination_dimension && dw <= sw && dh <= sh;
}

static int storage_valid(size_t stride, size_t length, uint32_t width, uint32_t height, size_t bytes_per_pixel) {
    // Width/height have already passed dimensions_valid. Check division before
    // multiplying even when a hostile caller supplies SIZE_MAX as its stride.
    return stride >= (size_t)width * bytes_per_pixel &&
        stride <= maximum_source_storage / height && stride * height <= length;
}

static int destination_valid(const uint8_t *destination, size_t length, uint32_t width, uint32_t height) {
    // Destination dimensions are <=1920, so the tightly packed product is bounded.
    return destination != NULL && (size_t)width * height * 4 <= length;
}

static inline double word_channel(const uint8_t *p) {
    // Byte loads permit independently padded/unaligned plane strides. No mask
    // or YUV transform: preserve the Swift/Metal identity GBR normalization.
    const uint16_t word = (uint16_t)((uint16_t)p[0] | ((uint16_t)p[1] << 8));
    const double value = (double)word * 255.0 / 65472.0;
    return value > 255.0 ? 255.0 : value;
}

static inline double interpolate(double a, double b, double c, double d, double horizontal, double vertical) {
    const double upper = a * (1.0 - horizontal) + b * horizontal;
    const double lower = c * (1.0 - horizontal) + d * horizontal;
    return upper * (1.0 - vertical) + lower * vertical;
}

static inline double source_coordinate(uint32_t destination, double scale, uint32_t extent) {
    const double value = ((double)destination + 0.5) * scale - 0.5;
    return value < 0 ? 0 : (value > (double)(extent - 1) ? (double)(extent - 1) : value);
}

static inline uint8_t channel(double x) {
    return (uint8_t)round(fmin(255.0, fmax(0.0, x)));
}

static inline double sample(const uint8_t *a, const uint8_t *b, size_t step, double sx,
                            double v, uint32_t width, int eight_bit) {
    const uint32_t l = (uint32_t)sx;
    const size_t left = (size_t)l * step;
    const size_t right = l + 1 < width ? left + step : left;
    if (eight_bit)
        return interpolate(a[left], a[right], b[left], b[right], sx - l, v);
    return interpolate(word_channel(a + left), word_channel(a + right),
                       word_channel(b + left), word_channel(b + right), sx - l, v);
}

int plank_pencil_image_convert(int bt709, int eight_bit, int subsampled,
    const uint8_t *green, size_t green_length, size_t green_stride,
    const uint8_t *blue_red, size_t blue_red_length, size_t blue_red_stride,
    uint32_t sw, uint32_t sh, uint8_t *destination, size_t destination_length, uint32_t dw, uint32_t dh) {
    if (!dimensions_valid(sw, sh, dw, dh) || green == NULL || blue_red == NULL ||
        (eight_bit && bt709) || (subsampled && (!bt709 || (sw & 1) || (sh & 1)))) return 0;
    const uint32_t cw = subsampled ? sw / 2 : sw, ch = subsampled ? sh / 2 : sh;
    const size_t step = eight_bit ? 1 : 2;
    if (!storage_valid(green_stride, green_length, sw, sh, step) ||
        !storage_valid(blue_red_stride, blue_red_length, cw, ch, 2 * step) ||
        green_stride * sh > maximum_source_storage - blue_red_stride * ch ||
        !destination_valid(destination, destination_length, dw, dh)) return 0;
    const double scale_x = (double)sw / dw, scale_y = (double)sh / dh;
    for (uint32_t y = 0; y < dh; ++y) {
        const double sy = source_coordinate(y, scale_y, sh);
        const double cy = subsampled ? source_coordinate(y, (double)ch / dh, ch) : sy;
        const uint32_t top = (uint32_t)sy, uv_top = (uint32_t)cy;
        const uint8_t *gy = green + (size_t)top * green_stride;
        const uint8_t *gy_next = top + 1 < sh ? gy + green_stride : gy;
        const uint8_t *uv = blue_red + (size_t)uv_top * blue_red_stride;
        const uint8_t *uv_next = uv_top + 1 < ch ? uv + blue_red_stride : uv;
        uint8_t *out = destination + (size_t)y * dw * 4;
        for (uint32_t x = 0; x < dw; ++x, out += 4) {
            const double sx = source_coordinate(x, scale_x, sw);
            const double cx = subsampled ? source_coordinate(x, (double)cw / dw, cw) : sx;
            const double g = sample(gy, gy_next, step, sx, sy - top, sw, eight_bit);
            double b = sample(uv, uv_next, step * 2, cx, cy - uv_top, cw, eight_bit);
            double r = sample(uv + step, uv_next + step, step * 2, cx, cy - uv_top, cw, eight_bit);
            if (bt709) {
                b -= 512.0 * 255.0 / 1023.0;
                r -= 512.0 * 255.0 / 1023.0;
                out[0] = channel(g + 1.8556 * b);
                out[1] = channel(g - 0.187324 * b - 0.468124 * r);
                out[2] = channel(g + 1.5748 * r);
            } else {
                out[0] = (uint8_t)round(b);
                out[1] = (uint8_t)round(g);
                out[2] = (uint8_t)round(r);
            }
            out[3] = 255;
        }
    }
    return 1;
}
