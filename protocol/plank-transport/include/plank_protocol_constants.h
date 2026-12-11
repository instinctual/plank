/* Derived from Moonlight common-C. See ../licenses/moonlight-common-c.txt.
 * Preserve the published numeric values when changing Host or Client code. */
#pragma once

#include "plank.h"

/* Color matrix. */
#define COLORSPACE_REC_601  0
#define COLORSPACE_REC_709  1
#define COLORSPACE_REC_2020 2
#define COLORSPACE_IDENTITY_GBR 3 // Full-range G,B,R planes signaled with matrix coefficients 0

/* Color range. */
#define COLOR_RANGE_LIMITED  0
#define COLOR_RANGE_FULL     1

/* Negotiated video format. */
#define VIDEO_FORMAT_H264            0x0001 // H.264 High Profile
#define VIDEO_FORMAT_H264_HIGH8_422  0x0002 // H.264 High 4:2:2 8-bit Profile
#define VIDEO_FORMAT_H264_HIGH8_444  0x0004 // H.264 High 4:4:4 8-bit Profile
#define VIDEO_FORMAT_H264_HIGH10_444 0x0008 // H.264 High 4:4:4 10-bit Profile
#define VIDEO_FORMAT_H264_HIGH10_422 0x0010 // H.264 High 4:2:2 10-bit Profile
#define VIDEO_FORMAT_H265            0x0100 // HEVC Main Profile
#define VIDEO_FORMAT_H265_MAIN10     0x0200 // HEVC Main10 Profile
#define VIDEO_FORMAT_H265_REXT8_444  0x0400 // HEVC RExt 4:4:4 8-bit Profile
#define VIDEO_FORMAT_H265_REXT10_444 0x0800 // HEVC RExt 4:4:4 10-bit Profile

// Masks for clients to use to match video codecs without profile-specific details.
#define VIDEO_FORMAT_MASK_H264   0x001F
#define VIDEO_FORMAT_MASK_H265   0x0F00
#define VIDEO_FORMAT_MASK_10BIT  0x0A18
#define VIDEO_FORMAT_MASK_YUV444 0x0C0C
#define VIDEO_FORMAT_MASK_YUV422 0x0012

/* Codec capabilities advertised during discovery. */
#define SCM_H264            0x00000001
#define SCM_HEVC            0x00000100
#define SCM_HEVC_MAIN10     0x00000200
#define SCM_H264_HIGH8_444  0x00040000 // Sunshine extension
#define SCM_HEVC_REXT8_444  0x00080000 // Sunshine extension
#define SCM_HEVC_REXT10_444 0x00100000 // Sunshine extension
#define SCM_IDENTITY_GBR_444 0x00800000 // PLANK identity G,B,R plane mapping
#define SCM_H264_HIGH10_444 0x01000000 // PLANK H.264 High 4:4:4 10-bit extension
#define SCM_H264_HIGH8_422  0x02000000 // PLANK H.264 High 4:2:2 8-bit extension
#define SCM_H264_HIGH10_422 0x04000000 // PLANK H.264 High 4:2:2 10-bit extension

// SCM masks to identify various codec capabilities
#define SCM_MASK_H264   (SCM_H264 | SCM_H264_HIGH8_422 | SCM_H264_HIGH8_444 | SCM_H264_HIGH10_422 | SCM_H264_HIGH10_444)
#define SCM_MASK_HEVC   (SCM_HEVC | SCM_HEVC_MAIN10 | SCM_HEVC_REXT8_444 | SCM_HEVC_REXT10_444)
#define SCM_MASK_10BIT  (SCM_H264_HIGH10_422 | SCM_H264_HIGH10_444 | SCM_HEVC_MAIN10 | SCM_HEVC_REXT10_444)
#define SCM_MASK_YUV444 (SCM_H264_HIGH8_444 | SCM_H264_HIGH10_444 | SCM_HEVC_REXT8_444 | SCM_HEVC_REXT10_444)
#define SCM_MASK_YUV422 (SCM_H264_HIGH8_422 | SCM_H264_HIGH10_422)

/* Normalized pen events and tools. */
#define LI_TOUCH_EVENT_HOVER       0x00
#define LI_TOUCH_EVENT_DOWN        0x01
#define LI_TOUCH_EVENT_UP          0x02
#define LI_TOUCH_EVENT_MOVE        0x03
#define LI_TOUCH_EVENT_CANCEL      0x04
#define LI_TOUCH_EVENT_BUTTON_ONLY 0x05
#define LI_TOUCH_EVENT_HOVER_LEAVE 0x06
#define LI_TOUCH_EVENT_CANCEL_ALL  0x07
#define LI_ROT_UNKNOWN 0xFFFF
#define LI_TOOL_TYPE_UNKNOWN 0x00
#define LI_TOOL_TYPE_PEN     0x01
#define LI_TOOL_TYPE_ERASER  0x02
#define LI_PEN_BUTTON_PRIMARY   0x01
#define LI_PEN_BUTTON_SECONDARY 0x02
#define LI_PEN_BUTTON_TERTIARY  0x04
#define LI_TILT_UNKNOWN 0xFF

/* Mouse buttons. */
#define BUTTON_ACTION_PRESS 0x07
#define BUTTON_ACTION_RELEASE 0x08
#define BUTTON_LEFT 0x01
#define BUTTON_MIDDLE 0x02
#define BUTTON_RIGHT 0x03
#define BUTTON_X1 0x04
#define BUTTON_X2 0x05

/* Keyboard events and modifiers. */
#define KEY_ACTION_DOWN 0x03
#define KEY_ACTION_UP 0x04
#define MODIFIER_SHIFT 0x01
#define MODIFIER_CTRL 0x02
#define MODIFIER_ALT 0x04
#define MODIFIER_META 0x08

/* Keyboard mapping flag. */
#define SS_KBE_FLAG_NON_NORMALIZED 0x01

/* Host input and control capabilities. */
#define LI_FF_PEN_TOUCH_EVENTS        0x01 // Normalized pen events supported; value retained
// Feature bit 0x02 is reserved (retired controller touch).
#define LI_FF_RAW_HID_TABLET          0x04 // PLANK encrypted raw HID tablet transport supported
#define LI_FF_DYNAMIC_VIDEO_BITRATE   0x08 // PLANK active-session video bitrate updates supported
#define LI_FF_ENCODER_TARGET_ACK      0x10 // PLANK exact startup target and applied-target acknowledgement supported
#define LI_FF_RAW_HID_FOCUS_SUSPEND   0x20 // PLANK preserves raw HID endpoints while client focus is suspended
#define LI_FF_LOCAL_CURSOR             PLANK_CURSOR_HOST_FEATURE_FLAG // PLANK host cursor shape/hotspot transport supported
