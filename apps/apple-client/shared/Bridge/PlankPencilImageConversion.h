// SPDX-License-Identifier: GPL-3.0-or-later
#ifndef PLANK_PENCIL_IMAGE_CONVERSION_H
#define PLANK_PENCIL_IMAGE_CONVERSION_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Bounded, allocation-free bilinear conversion into tightly packed opaque BGRA.
// The source is the complete image, with the same pixel-centre transform as the
// Swift reference codec. Return 1 on success, 0 for invalid storage/dimensions.
// The caller holds the pixel buffer lock. Both full-range xf44 profiles use
// the same 10-bit plane layout. Select BT.709 for Mac and identity for Linux.
int plank_pencil_image_convert_xf44(int bt709,
    const uint8_t *green, size_t green_length, size_t green_stride,
    const uint8_t *blue_red, size_t blue_red_length, size_t blue_red_stride,
    uint32_t source_width, uint32_t source_height,
    uint8_t *destination, size_t destination_length,
    uint32_t destination_width, uint32_t destination_height);

#ifdef __cplusplus
}
#endif
#endif
