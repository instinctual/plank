# Upstream Integration Baseline

## Pinned Starting Points

PLANK retains the histories and notices of its upstream projects. These
revisions describe the original integration. They are historical references.

| Component | Release | Commit |
| --- | --- | --- |
| Sunshine | `v2026.817.185037` | `f0ea53694420d48303c6cfe95b12136c65ed5af5` |
| Moonlight-Qt | `v6.1.0` | `f786e94c7b2f943e24e65d7d74deb539b827fc84` |
| moonlight-common-c | Moonlight-pinned | `8599b6042a4ba27749b0f94134dd614b4328a9bc` |
| Build dependencies | `v2026.724.203728-plank.4` | `4a54a631f8c217318c15c070141e3690a938d3e6` |

## Current source

The Linux Host, desktop Client, streaming core, Kymux and media recipes are
tracked here. Only the external Linux Host dependencies listed in
[.gitmodules](../../.gitmodules) need submodule initialization. Run
`./scripts/maintenance/verify-upstream-pins.sh` to check the integrated trees
and, in a full clone, their ancestry.

## Linux Host

- `apps/host/linux/src/video.cpp` qualifies the NVENC profiles from
  [the shared catalog](../../protocol/plank-transport/include/plank_encoding_profiles.h)
  using a private IDR per eligible profile. NvFBC opens once for these tests.
  Native X11 can independently qualify the HEVC 10-bit profile if NvFBC fails.
- NvFBC provides 8-bit pixels. Its 10-bit output is **8-bit-source/up-converted**.
  Native X11 uses Mutter RGB10 or the XShm fallback. The conversion completes
  before the encoder maps its input surface. All Linux profiles use full-range
  4:4:4 identity planes in G, B, R order.
- `apps/host/linux/src/nvenc/nvenc_cuda.cpp` owns the CUDA registration,
  live bitrate updates, synchronous bitstream readout and reference invalidation.
  The sender owns the compressed frame after the driver releases the buffer.

## Desktop Client

- `apps/client/app/streaming/session.cpp` negotiates the selected profile and
  submits complete frames from the native transport. The shared C core in
  `apps/client/streaming-core` validates parameter sets and exposes views into
  owned frames. A decoder reference prevents reuse even across session teardown.
- Both Qt Clients pull frames. The platform renderers in
  `apps/client/app/streaming/qt` use EGL on Ubuntu and Metal on macOS.
  Hardware decoding must pass an exact-format test. Only H.264 is eligible for
  a matching software decoder on desktop. Native Apple clients use VideoToolbox.
- `protocol/plank-transport` and `third_party/kyber-kymux` carry streaming
  traffic over QUIC, with RaptorQ for video. The Client coalesces keyframe
  requests and cancels pending retries when the session ends.

The [acceptance criteria](../development/acceptance-criteria.md) cover the
hardware checks that remain necessary after source and package tests.
