# PLANK encoding profile negotiation

The C/Objective-C/C++ catalog in
[`plank_encoding_profiles.h`](plank-transport/include/plank_encoding_profiles.h)
is shared by the desktop Client, Linux Host and macOS Host. It owns append-only
bookmark IDs, wire tuples, capture compatibility, explicit-mode limits and
initial bitrates. It is product policy, not a hardware capability declaration:
Hosts still probe their encoders and Clients still test the exact decoder format.
Dynamic Match Client geometry has separate canvas limits, so the explicit
bookmark limits do not constrain Retina desktop sizes. This consolidation does
not change any stored ID, wire schema or negotiated format.

Each PLANK workstation bookmark stores one capture source and one
complete encoding profile. The profile fixes the encoder backend, codec,
precision, chroma sampling, range, and color transform. The client advertises
exactly the saved format and the host must either acknowledge and produce that
same tuple or reject the launch. Neither side silently substitutes a different
backend or format.

| Capture source | Bookmark profile | Backend | Video format | Chroma | Depth | Color transform |
| --- | --- | --- | --- | ---: | ---: | --- |
| NvFBC 8-bit | H.264 8-bit 4:4:4 NVENC | `nvenc-direct` | `0x0004` | 4:4:4 | 8 | Identity GBR |
| NvFBC 8-bit | H.265 8-bit 4:4:4 NVENC | `nvenc-direct` | `0x0400` | 4:4:4 | 8 | Identity GBR |
| NvFBC 8-bit | H.265 10-bit 4:4:4 NVENC | `nvenc-direct` | `0x0800` | 4:4:4 | 10 | Identity GBR; 8-bit source up-converted |
| Native X11 — 10-bit source | H.265 10-bit 4:4:4 NVENC (default) | `nvenc-direct` | `0x0800` | 4:4:4 | 10 | Identity GBR |
| ScreenCaptureKit | H.265 10-bit 4:2:0 | `videotoolbox` | `0x0200` | 4:2:0 | 10 | Full-range BT.709 YCbCr |
| ScreenCaptureKit | H.265 10-bit 4:4:4 | `videotoolbox` | `0x0800` | 4:4:4 | 10 | Full-range BT.709 YCbCr |

Identity GBR is full range with `matrix_coefficients=0`, `Y=G`, `U=B`, and
`V=R`. Native X11 offers H.265 NVENC 10-bit 4:4:4. NvFBC defaults to the same
encoding profile and also offers H.264 and H.265 NVENC 8-bit 4:4:4.

Linux bookmark profile IDs 0–3 are reserved. Hardware profiles keep their
existing IDs and wire tuples. A Host advertises only modes qualified on its GPU.

For the NvFBC HEVC 10-bit NVENC tuple, CUDA expands each 8-bit BGRA component
to the MSB-aligned 10-bit identity plane before NVENC. This preserves all 256
source code values and gives the 10-bit transform/quantization pipeline more
headroom, but it does not claim native 10-bit capture precision. H.264 10-bit
NVENC is not offered because the qualified Ampere and Turing hosts do not
support it.

H.264 NVENC is limited to a maximum encoded dimension of `4096x2160`. The
Client disables `5120x2160` in both bookmark editors while an H.264 NVENC
profile is selected and moves an existing incompatible selection to
`4096x2160`. HEVC NVENC profiles retain the qualified
`5120x2160` mode. Bookmark persistence independently rejects an explicit
virtual-display mode that exceeds the selected H.264 NVENC profile limit.

`tests/protocol/nvfbc-hevc10-nvenc-v1.json` is the exact negotiation and
pipeline test vector for this tuple. Hosts must reject it when feature `0x2000`
is absent or when the direct NVENC HEVC Rext 10-bit 4:4:4 probe fails.

[PLANK Vision](../apps/apple-client/visionos-native/README.md#workstation-bookmarks)
checks its selected tuple against the same catalog and uses the desktop
test frames. Vision requires hardware decoding for every codec, including
H.264. It rejects a failed device probe or a different format in the Host
reply. iPad and the native Mac pilot retain their fixed HEVC profile.

Desktop Client decoder choice is internal and profile-specific. The client attempts a real
exact-format hardware test frame first, validates decoded bit depth, chroma
geometry, full-range identity metadata, and renderer import. H.264 may fall back
to FFmpeg software decoding of the same bookmark format; HEVC cannot. It never changes codec,
depth, or chroma to make a hardware probe succeed. On the qualified Intel NUC:

- H.264 4:4:4 profiles use software decode because the iHD VA-API driver does
  not expose an H.264 4:4:4 decode profile.
- H.265 8-bit 4:4:4 may use VA-API Main 4:4:4 with an AYUV surface imported as
  packed RGB and identity-channel reordered in the presentation shader.
- H.265 10-bit 4:4:4 may use VA-API Main 4:4:4 10 with a Y410 surface imported
  as XR30.

HEVC requires an exact hardware path on both desktop Clients. A failed test
frame or import gate stops the connection with a clear hardware-decoding error;
it does not silently start a software HEVC stream. H.264 retains exact-format
software decoding when hardware cannot support the selected profile, including
NVENC H.264. If neither permitted path works, the connection fails clearly.
