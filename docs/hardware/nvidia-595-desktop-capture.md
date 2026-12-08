# 10-bit desktop capture on NVIDIA R595

Linux bookmarks offer **Native X11 — 10-bit source** and **NvFBC — 8-bit source**.
With the Host's GNOME extension enabled, Native X11 can send a complete
10-bit compositor frame to HEVC NVENC on the GPU. Native X11 uses XShm for
software H.264 and when compositor capture is unavailable. Both capture
choices use NVIDIA's Xorg driver. The table below records the 1.4.27
baseline, followed by the compositor measurements.

## What the two capture paths deliver

| Linux Host capture | Source and path to the encoder | Evidence |
| --- | --- | --- |
| NvFBC | The Host requests BGRA8888 in CUDA memory. A 10-bit encoding profile expands those 8-bit channel values before encoding. | Under the motion test that exposed tearing in Native X11, the operator saw clean playback after switching to NvFBC with the same codec and footage. |
| Native X11 10-bit | The Host checks for a depth-30 XComposite overlay and the expected RGB masks. It reads packed RGB10 into reusable X shared memory. The x264 path unpacks directly into 10-bit GBR planes. The HEVC NVENC path uploads the packed pixels to CUDA and produces full-range 10-bit 4:4:4 identity planes. | A visible 0–1023 grayscale ramp round-tripped exactly at 5120×2160. A 5K NVENC session delivered 68,450 frames at approximately 60 fps. The mean XShm readback was 8.74 ms. |

At 5120×2160 the packed image is 44,236,800 bytes. At 60 fps, reading each full frame into system memory moves 2.65 GB/s of pixel payload. NVENC needs a transfer back to the GPU as well. Those are calculated payload sizes. The session timing above measures the X11 read itself. A depth-30 desktop can still contain windows rendered at 8-bit precision, and a lossy encode has its own error. The exact ramp result was measured at capture. [NVIDIA R595 depth-30 documentation](https://download.nvidia.com/XFree86/Linux-x86_64/595.104.02/README/depth30.html) · [Capture precision test](rocky-hardware-test-host-x11-native10-2026-08-26.md) · [Installed HEVC session timings](../development/plans/native10-buffer-reuse.plan) · [Released CUDA conversion](https://github.com/instinctual/plank-host-linux/blob/8b02eac3119245374cb2c7cb01471b0ac1d2adf6/src/platform/linux/cuda.cu#L431-L494)

## What R595 exposes

- **NvFBC.** The released Host uses the Linux API 1.7 header. We inspected NVIDIA's API 1.9 header from Linux Capture SDK 9.0.0 as well. Both offer ARGB, RGB, NV12, YUV444P, RGBA and BGRA, all with 8-bit components. Neither exposes a packed RGB10 desktop surface. SDK 9's DirectPid backend targets an individual Vulkan process. Its PipeWire backend targets Wayland desktops. [NVIDIA Capture SDK](https://developer.nvidia.com/capture-sdk) · [Released capture format](https://github.com/instinctual/plank-host-linux/blob/8b02eac3119245374cb2c7cb01471b0ac1d2adf6/src/platform/linux/cuda.cpp#L1108-L1121) · [PLANK qualification probe](../../probes/nvfbc/plank-probe-nvfbc.cpp)
- **DRM/KMS.** On December 7, 2026, the reference RTX 6000 Ada was running 595.104.02 with `nvidia_drv.so` loaded and a 5120×2160 depth-30 X screen. NVIDIA DRM modesetting was enabled. All four public DRM display controllers were inactive and all 12 planes had framebuffer ID zero. A KMS grabber had no live desktop framebuffer to import. The earlier successful XB30/DMA-BUF test used a synthetic buffer while Xorg was stopped. [FFmpeg KMS capture requirements](https://ffmpeg.org/ffmpeg-devices.html#kmsgrab) · [Direct KMS control](rocky-hardware-test-host-2026-08-19.md#direct-drm-experiment)
- **GNOME/PipeWire.** The reference Host runs Rocky's Mutter 40.9-29.el9_7. Its screencast producer offers only `SPA_VIDEO_FORMAT_BGRx` in both format-negotiation branches. The Rocky source package carries no patches changing that file. Requesting 10-bit in a PLANK consumer or importing the same buffer as DMA-BUF cannot recover the two missing bits. [Mutter format negotiation](https://github.com/GNOME/mutter/blob/40.9/src/backends/meta-screen-cast-stream-src.c#L917-L962) · [Rocky 9.7 source RPM](https://dl.rockylinux.org/vault/rocky/9.7/AppStream/source/tree/Packages/m/mutter-40.9-29.el9_7.src.rpm)
- **GLX, CUDA and fences.** Earlier tests copied from the compositor's actual 10-bit GLX drawable into a PLANK-owned texture. The precision checks passed. Longer numbered-frame tests still mixed two source frames in 25 of 300 captures on the GLX readback and 29 of 300 on the CUDA variant. A matched run with an imported source fence mixed 5 of 450 frames, versus 4 of 450 without it. Waiting for our copy to finish cannot repair a mixed source. The first point where the desktop becomes mixed remains unresolved. [Khronos synchronization contract](https://registry.khronos.org/OpenGL/extensions/EXT/GLX_EXT_texture_from_pixmap.txt) · [PLANK investigation checkpoint](../../HANDOFF.md#native10-state)

## Recommendation

Keep both shipping capture choices. No documented R595 API we found gives stock PLANK an immutable 10-bit snapshot of the entire active NVIDIA Xorg desktop on the GPU. A useful vendor question is whether NVIDIA supports a completed RGB10 desktop surface on R595 with a defined lifetime and synchronization point.

The software experiment worth considering is **compositor-provided capture**. Mutter already has monitor capture callbacks during painting. A prototype would have the compositor render or copy one completed monitor view into an owned 10-bit GPU buffer and keep that buffer stable until PLANK finishes reading it. That would require new producer-side integration and verification that the NVIDIA X11 backend can export or share the buffer. PLANK could then reuse its existing CUDA identity conversion and NVENC path. The candidate below implements this producer in a GNOME Shell extension. [Mutter paint callbacks](https://github.com/GNOME/mutter/blob/40.9/src/backends/meta-screen-cast-monitor-stream-src.c#L355-L387) · [Mutter monitor framebuffer capture](https://github.com/GNOME/mutter/blob/40.9/src/backends/meta-screen-cast-monitor-stream-src.c#L531-L595)

Before integrating anything, require exact reproduction of separate 1,024-code R/G/B ramps before encoding, and zero mixed-frame markers in sustained fullscreen playback and composited multi-window scenes at 3840×2160 and 5120×2160 at 60 Hz. Measure capture-to-NVENC submission p50/p95/p99, missed frames and whether a system-memory readback remains. Keep the existing x264 path available. The December review read driver and display state and examined existing test results. It introduced no new capture backend or live playback benchmark.

## Isolated compositor experiment, December 7, 2026

The `native10-compositor-capture` branch contains an uninstalled Mutter 40.9 test plugin. At the end of `paint-view` it repaints the whole monitor view into an owned RGB10_A2 texture. A CUDA device-to-device copy and an interprocess completion event hand the packed pixels to a separate consumer. Until that consumer releases its frame, the producer skips publication and keeps drawing. The production Xorg server, PLANK Host and display driver continued running throughout. [Probe and reproduction commands](../../probes/linux/mutter-native10/README.md)

**Precision and coherence.** A private headless Mutter instance rendered on the RTX 6000 Ada with driver 595.104.02. Four 3,600-frame runs covered 3840×2160 and 5120×2160, each with a fullscreen synthetic actor and a scene containing two overlapping actors. All **14,400 frames** passed. The verifier checked the RGB ramps, markers on every scanline, and every pixel on the first, last and every sixtieth frame. Delaying the first read while the scene continued to advance preserved the original frame. The verifying consumer downloaded each frame and delivered 57.96–58.92 fps in these runs. [Hosted build of the hardware probes](https://github.com/instinctual/plank/actions/runs/47903076462)

**Real application windows.** In a separate depth-30 Xvfb/Mutter test, an independent X11 process alternated exact RGB10 pixmaps in one fullscreen window and in two overlapping windows. All 240 measured frames across the four size/scene combinations passed. This exercised real X11 window composition with Mesa software rendering. The GPU test above used synthetic actors. The private headless Xwayland on the qualification GPU had a depth-24 root and zero depth-30 visuals.

**HEVC NVENC.** The consumer used the Ada identity-conversion kernel extracted unmodified from the verified PLANK 1.4.27 RPM. Both paths below used that kernel, the same scene, P1 low-latency HEVC Rext 10-bit 4:4:4 and a 150 Mbps target. Each cell represents 1,200 encoded pictures. The interval starts before the full repaint and ends when `nvEncEncodePicture` returns. Timing runs check pixels on the first and last picture to keep diagnostic downloads out of the steady-state timing. [Hosted build of the encoder probe](https://github.com/instinctual/plank/actions/runs/47906923254)

| Resolution and synthetic scene | GPU handoff p50 / p95 / p99 (ms) | Shared RAM + upload p50 / p95 / p99 (ms) | Delivered fps, GPU / RAM |
| --- | ---: | ---: | ---: |
| 3840×2160 fullscreen | 0.75 / 0.79 / 0.86 | 4.22 / 5.99 / 6.15 | 59.92 / 59.88 |
| 3840×2160 overlapping actors | 0.76 / 0.81 / 1.01 | 4.25 / 4.31 / 4.42 | 59.88 / 59.88 |
| 5120×2160 fullscreen | 1.17 / 1.43 / 1.49 | 7.73 / 7.81 / 7.99 | 59.86 / 42.40 |
| 5120×2160 overlapping actors | 0.90 / 1.33 / 1.60 | 7.86 / 7.99 / 8.28 | 59.86 / 39.66 |

An additional 300 GPU frames at each size passed per-frame pixel checks while encoding. The synthetic 4K and 5K access units both decoded independently to full-range `gbrp10le`, matrix coefficient 0. The RAM control used the same compositor's GL readback into pinned shared memory. The shipping XShm path also involves an X server request and a different capture source. The installed comparison below measures that path directly.

## Compare the two sources in a Flame session

The 1.4.28 Linux Host candidate installs a GNOME Shell 40 extension. It starts
disabled. Use a depth-30 GNOME/Xorg desktop on R595 and the existing PLANK Client.
In the bookmark choose **Native X11 — 10-bit source** and **HEVC NVENC 10-bit 4:4:4**.
Clients through 1.4.28 label the same saved source **Native X11/XShm**.
Keep the same display layout, resolution, bitrate, frame rate and moving clip
for both connections. The extension switch belongs to the **Host desktop user**.

1. Install the candidate RPM on the test Host during the agreed window. The
   package restarts the Host service on upgrade. In a terminal on the Host
   desktop run `gnome-extensions info native10@plank.instinctual.la`. If GNOME
   has not discovered the newly installed extension, log out and back in once
   after saving work.
2. With the extension disabled, connect and replay the clip. In the Host log
   check the most recent `Native10 capture source=xshm` entry. Note where the
   horizontal step appears.
3. While the baseline session is still open, run
   `gnome-extensions enable native10@plank.instinctual.la` in a terminal on
   the Host desktop. Disconnect and reconnect with the **same bookmark**.
   The most recent `Native10 capture source=mutter-gpu` line confirms the first
   completed GPU frame. Compare the same clip and motion at the same display
   size, including full-screen playback and overlapping windows.
4. To return to XShm, run `gnome-extensions disable native10@plank.instinctual.la`
   from the same desktop and reconnect. The default Host log is
   `/var/log/plank/host.log`.

Only the direct HEVC NVENC Native10 path attempts the new source. The Linux
worker checks the active X11 login against the supervisor attachment and
authenticates the local Unix peer. GNOME accepts only a local UID-0 Host.
The Host passes a dedicated, cleared CUDA allocation by file descriptor.
Mutter repaints the selected rectangle in an owned RGB10 framebuffer, copies
it into the shared GPU allocation and publishes after the GPU completes.
The worker copies it into an encoder-owned image before asking for another
frame. The existing HEVC 4:4:4 identity kernel consumes that GPU image.
One unscaled compositor view must contain the requested capture rectangle.
A missing extension, unsupported geometry or failed initial handoff selects
the existing XShm path. A lost producer reinitializes capture. The greeter,
software encoding and the NvFBC bookmark retain their existing capture paths.

**Candidate qualification.** The finished RPM passed a Rocky installation
transaction dry run. Its extension enabled and disabled on a private GNOME 40
Xorg desktop and rejected connections from an ordinary desktop process. On
NVIDIA 595.104.02, the packaged compositor library and the candidate's Ada
conversion kernel completed two consecutive 120-frame HEVC encodes at each
of 3840×2160 and 5120×2160. The source pixel checks passed and FFmpeg decoded
a sample at each size as full-range identity `gbrp10le`.
[Candidate build and artifact](https://github.com/instinctual/plank/actions/runs/47915972950)

## Installed performance and color

The installed 1.4.28 Rocky Host and 1.4.27 Ubuntu Client streamed a Flare loop
at 5120×2160 with a 60 fps target, 75 Mbps and full-range HEVC 10-bit 4:4:4
identity. The Host log confirmed the active capture source for each pass.

| Host measurement | XShm | Compositor |
| --- | ---: | ---: |
| Average whole-GPU utilization | 72.0% | 35.3% |
| Average PLANK Host CPU, percent of one core | 38.4% | 19.6% |
| NVENC input preparation, median | 2.02 ms | 0.11 ms |
| Capture timestamp to encoded packet, median / p95 | 14.80 / 21.71 ms | 16.68 / 23.65 ms |
| Interval between encoded frames, p95 | 24.71 ms | 23.76 ms |

Utilization samples cover 70 seconds of XShm and 66 seconds of compositor
capture on the same moving loop. Timing percentiles use the final 2,048
frames of each pass. The Host timestamps XShm just before readback and
the compositor just before repaint. Both paths averaged about 60 fps over
their full passes. The operator reported clean playback on this loop. In a
later session, the operator replayed the original clip that had shown the
stepped tear. The same moving edge looked clean with compositor capture.

For each ramp, the Client recorded 60 received HEVC frames at decoder input.
The frames decoded as full-range `gbrp10le`. Corresponding pixels on 33
scanlines per ramp were compared against stable depth-30 source samples. In
the gray ramp, 99.935% of channel values were within one code and every value
was within two. The gray ramp and each active RGB stripe yielded all 1,024
decoded values when pooled across the sampled positions and frames.

| Stripe interior | Within one code of the source | Maximum absolute error |
| --- | ---: | ---: |
| Red | 99.703% | 2 codes |
| Green | 99.9997% | 2 codes |
| Blue | 99.942% | 4 codes |

Both inactive channels stayed exactly zero throughout the sampled stripe
interiors. In eight scanlines straddling each sharp boundary, the largest
signal in a source-zero channel was 4 codes at red–green and 8 at green–blue,
on a scale of 0–1,023. These comparisons measure decoded video pixels.

### NvFBC and encoder comparisons

On the same playback loop, at 5120×2160, 60 fps and a 75 Mbps encoder
target, whole-GPU utilization averaged 34.5% with compositor capture and
33.2% with NvFBC. Both runs held the graphics clock at 2,505 MHz and
delivered 60.0 decoded fps. NvFBC supplied an 8-bit source for its 10-bit
HEVC stream. With the same loop playing after disconnect, the GPU averaged
39.4% utilization at 568 MHz. Compare clocks alongside utilization.

Over the same 67-second runs, PLANK Host, GNOME Shell and Xorg together
averaged 0.39 CPU core with compositor capture and 0.37 with NvFBC.
The playback application averaged 4.10 and 4.09 cores respectively.

On the original tear-test segment, the only encoder setting changed was
NVENC multipass. Both runs used HEVC P1, full-range 10-bit 4:4:4,
zero lookahead, and the same 75 Mbps target.

| Measured on the live loop | Quarter-resolution two-pass | Single-pass |
| --- | ---: | ---: |
| Host encode call, median | 4.99 ms | 4.11 ms |
| Host encode call, p95 | 5.11 ms | 4.50 ms |
| Host encode call, p99 | 5.20 ms | 5.02 ms |
| Mean video payload received | 62.7 Mbps | 58.2 Mbps |

Each latency sample covers 1,499 encode calls, including the driver's
bitstream wait. The operator saw no difference in the original clip.
The comparison used a temporary service override. The running Host's
original quarter-resolution two-pass configuration was verified after
restoration.

After a graphical logout, the 4096×2160 and 1024×2160 virtual outputs
reappeared centered within an 8192×2160 X screen. Their modes still matched
the bookmark. The Host negotiated 5120×2160, captured the full X screen with
XShm, and scaled it to the stream. The resulting image was squeezed and
absolute pointer input was offset. Reapplying the same output modes at
x=0 and x=4096 with a 5120×2160 framebuffer restored verified compositor
capture in the active session. The operator confirmed mouse alignment at
both edges. The first incorrect capture was at the sign-in screen before
the Host restart. The component that expanded the X screen is unconfirmed.

### Real-footage NVENC quality comparison

Three four-second excerpts with lower, middle and higher motion came from
one 3840×2160, 24 fps, full-range Rec.709 RGB DPX sequence. The source had
12-bit samples. Two independent readers agreed on sampled source values
before rounding each channel once to the nearest full-range 10-bit value.
Both modes read the same 288 converted frames. Each encoder produced 720
pictures at 60 fps using the same 3:2 cadence in a 5120×2160 canvas.
Scoring used the original 3840×2160 picture area at 1:1 scale.

| At a 75 Mbps target | Quarter-resolution two-pass | Single-pass |
| --- | ---: | ---: |
| Actual HEVC payload | 63.13 Mbps | 59.49 Mbps |
| Median encode time in the isolated encoder | 6.74 ms | 5.81 ms |
| 95th percentile encode time | 8.05 ms | 7.51 ms |
| RGB PSNR, pooled over all active picture samples | 33.89 dB | 33.96 dB |
| Mean sampled RGB SSIM | 0.8180 | 0.8214 |
| RGB PSNR for the first presentation of each source frame | 33.29 dB | 33.51 dB |

Timing covers NVENC submission through bitstream availability, including
input mapping. Each excerpt began with one IDR. SSIM sampled 8×8 windows
per channel on a 64-pixel grid with offsets that varied by frame.
In a second comparison, adjusting the higher-payload mode brought actual
rates within 1% for each excerpt. Single-pass led by 0.09–0.18 dB on RGB
PSNR and by 0.0049–0.0072 on sampled SSIM. These results cover the tested
Ada GPU, HEVC 10-bit 4:4:4 profile and footage.

The trimmed 10-bit DPX export contained 623 consecutive source frames at
24 fps. Each pass encoded the complete sequence continuously into 1,558
stream pictures at 60 fps. Both streams were decoded and every picture
was compared with the directly unpacked source. An independent DPX
decoder agreed on all RGB samples of ten source frames spread across the clip.
No source frame was entirely black.

| Whole clip at a 75 Mbps target | Quarter-resolution two-pass | Single-pass |
| --- | ---: | ---: |
| Actual HEVC payload | 64.91 Mbps | 59.51 Mbps |
| Pooled RGB PSNR | 34.82 dB | 34.86 dB |
| Mean sampled RGB SSIM | 0.8284 | 0.8301 |
| Median encode time | 4.99 ms | 4.16 ms |
| 95th percentile encode time | 5.09 ms | 8.57 ms |

With actual payloads matched within 0.86%, two-pass scored 34.67 dB at
59.00 Mbps and single-pass scored 34.86 dB at 59.51 Mbps. The diagnostic
submitted at up to 25 pictures per wall-clock second alongside the active
workstation. Its bitrates use the 60 fps stream timeline. Encoder-call
timings exclude this submission pacing.

Four replays used the same 144 source frames, with single-pass at the start
and end. Single-pass p95 was 8.43 ms in a run with median sampled GPU
utilization of 100% and 4.30 ms in a run at 3%. Both two-pass runs
measured 5.13 ms at 1–3%.
The repeated encodes were byte-identical within each mode. The difference
in background load limits conclusions about worst-case latency.

### Linux Host NVENC settings

The 1.5.00 candidate ships `nvenc_twopass = auto` in the
`[nvenc-encoder]` section of `/etc/plank/host.conf`. This selects single-pass
for HEVC and quarter-resolution two-pass for H.264 at encoder initialization.
An explicit `disabled`, `quarter_res` or `full_res` selects that mode for both
codecs. The same encoder handles NvFBC and Native X11. The Host creation log
reports the active pass mode. Lookahead and B-frames remain disabled.

All of the following HEVC runs used the complete 623-frame 10-bit sequence,
the same 75 Mbps target, the same 60 fps stream clock and the same R595 Ada
GPU. Each row changes one setting from P1 single-pass with spatial AQ off,
a one-frame VBV and driver-selected splitting. RGB PSNR is measured over
the source picture area. The payload rate and picture sizes precede FEC.

| Configuration | Payload (Mbps) | Median encode (ms) | RGB PSNR (dB) | 99th percentile picture (KiB) |
| --- | ---: | ---: | ---: | ---: |
| P1 single-pass | 59.51 | 4.19 | 34.86 | 201.5 |
| P2 | 59.14 | 4.97 | 34.91 | 202.9 |
| P3 | 58.06 | 5.57 | 34.91 | 203.7 |
| P4 | 58.18 | 5.84 | 34.91 | 207.8 |
| P5 / P6 | 48.82 | 14.45–14.47 | 34.63 | 154.8 |
| P7 | 48.64 | 14.45 | 34.64 | 155.1 |
| Spatial AQ on | 59.74 | 5.13 | 34.71 | 200.6 |
| VBV +50% | 69.66 | 4.17 | 35.08 | 263.1 |
| VBV +100% | 72.40 | 4.17 | 35.14 | 297.9 |
| VBV +400% | 72.58 | 4.17 | 35.41 | 419.3 |
| Split encoding disabled | 49.70 | 8.00 | 34.58 | 155.2 |
| Split encoding forced | 59.51 | 4.17 | 34.86 | 201.5 |
| Full-resolution two-pass | 65.42 | 6.96 | 34.81 | 147.9 |

P1 leaves the most encode-time headroom here. The driver reported three
NVENC engines. At 2160 pixels high, `driver_decides` and forced splitting
produced byte-identical HEVC streams at P1. NVIDIA documents that automatic
splitting depends on the GPU, frame height, tuning, and preset. [NVIDIA SDK
13.0 encoder guide](https://docs.nvidia.com/video-technologies/video-codec-sdk/13.0/nvenc-video-encoder-api-prog-guide/index.html#multi-nvenc-split-frame-encoding-in-hevc-and-av1)

Spatial AQ improved PSNR in sampled flat areas from 40.20 to 40.32 dB and
reduced it in textured areas from 30.36 to 29.78 dB. These measurements
used the first presentation of every source frame and identical 8×8 regions
in both encodes. With a priority on fine texture and latency, keep AQ off.
NVIDIA describes how this setting redistributes bits toward flat regions.
[Spatial AQ](https://docs.nvidia.com/video-technologies/video-codec-sdk/13.0/nvenc-video-encoder-api-prog-guide/index.html#spatial-aq)

The one-frame VBV was the 1.5.00 control. A larger VBV increased quality
at the cost of larger picture bursts. At +400 the rate controller
can budget five average pictures. The measured median encode time stayed
within 0.02 ms of the one-frame setting. The additional 218 KiB in a
99th-percentile picture takes about 18 ms to transmit at 100 Mbps or 1.8 ms
at 1 Gbps, before FEC and transport overhead. This calculation describes
wire time. End-to-end input latency requires a separate measurement.
NVIDIA recommends a small VBV for low-latency streaming. [NVENC settings
by use case](https://docs.nvidia.com/video-technologies/video-codec-sdk/13.0/nvenc-video-encoder-api-prog-guide/index.html#recommended-nvenc-settings)

On this clip the single
largest picture was 1,577 KiB in single-pass, 247
KiB in quarter-resolution two-pass and 177 KiB in full-resolution two-pass.
The single-pass outlier was a predicted picture. Administrators with
bandwidth-constrained links can select two-pass when suppressing peaks
matters more than median encode time.

For H.264 at 3840×2160, the test used the Host's planar 8-bit 4:4:4 input.
The driver advertised CABAC support. Both explicit entropy requests produced
byte-identical streams, and an independent FFmpeg header trace confirmed
CAVLC in the picture parameter set. Keep `nvenc_h264_cavlc = false` so
other supported hardware can honor the CABAC request.

H.264 showed a different pass-mode trade-off from HEVC. At the same
75 Mbps target, single-pass used 40.97 Mbps and scored 33.41 dB. Quarter
two-pass used 71.82 Mbps and scored 34.13 dB. Their median encode times
were 6.99 and 8.65 ms, and their largest pictures were 763 and 492 KiB.
Full-resolution two-pass also scored 34.13 dB and took 13.09 ms. At
matched actual rates around 41 Mbps, single-pass scored 0.27 dB higher
than quarter-resolution two-pass. The H.264 default favors image quality
at the chosen interactive target and smaller peak pictures. Single-pass
is available for installations that prioritize encode time.

### Whole-system playback and compositor frame rate

The Rocky 1.5.00 Host candidate and Ubuntu 1.4.27 Client streamed a looping
Flare segment at 5120×2160, 60 fps, HEVC 10-bit 4:4:4, 75 Mbps, P1 single-pass.
Both virtual outputs ran at 60 Hz. The first comparison used
`nvenc_vbv_increase = 400`. Each row covers 70 seconds after 10 seconds of
warm-up. NvFBC ran continuously for its two consecutive windows. The Host
verified a 10-bit Mutter surface on each Native connection. NvFBC supplied
8-bit source pixels to the same encoder profile.

| Capture | Host busy CPU cores | GPU busy | NVENC busy | Client received / decoded fps | Client rendered fps | Mean Host processing |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Flare playing, disconnected | 5.21 | 33.2% | 0% | — | — | — |
| Native, first connection | 5.63 | 33.2% | 26.0% | 58.69 | 57.91 | 21.27 ms |
| NvFBC, first window | 4.96 | 35.8% | 25.6% | 60.00 | 59.13 | 18.42 ms |
| NvFBC, second window | 4.92 | 33.5% | 25.6% | 59.91 | 59.22 | 18.01 ms |
| Native, second connection | 5.79 | 32.3% | 13.4% | 39.84 | 39.76 | 39.20 ms |

Flare used 3.98–4.01 CPU cores throughout. GNOME Shell averaged 0.88–1.02 cores
with Native and 0.10 with NvFBC. The Host GPU graphics clock averaged 2,505 MHz
in all connected windows and 625 MHz while disconnected. GPU memory use
averaged 3,846–3,847 MiB with Native and 3,489 MiB with NvFBC.

In the second Native window all 70 one-second readings were below 45 fps.
The Client reported zero network frame drops in 68 of them. At session close,
the Host reported zero video send-queue drops. Its median time to obtain a
compositor frame was 50.00 ms, compared with 16.66 ms in the first Native
session. Median encoding and packetization took 4.24 and 4.17 ms respectively.
These medians cover the last 2,048 samples in each session. When the encoder
waits 33.3 ms for a fresh capture it can send the previous image again, so
Client fps can exceed the rate of newly captured desktop images.

An earlier 67-second Native run delivered 60.0 decoded fps. To repeat the
source switches, the Host was restarted once with the packaged VBV setting
of `0`. The same Host process ran all three passes below. The NvFBC control
window lasted 40 seconds. Each Native window lasted 70 seconds after warm-up.

| Capture, in order | Host busy CPU cores | GPU busy | Client decoded fps | Client rendered fps | Mean Host processing |
| --- | ---: | ---: | ---: | ---: | ---: |
| Native | 5.31 | 35.1% | 59.98 | 59.57 | 7.50 ms |
| NvFBC | 5.58 | 31.0% | 60.00 | 59.53 | 13.03 ms |
| Native after returning from NvFBC | 5.33 | 35.8% | 59.99 | 59.58 | 16.45 ms |

All three control windows recorded zero network frame drops. During the
final Native pass, 1,196 measured intervals between fresh compositor frames
averaged 16.67 ms. Median request-to-paint time was 14.23 ms. Median paint
submission took 0.39 ms, and the wait from submitting the GPU copy until
notifying the Host was 1.45 ms. These stage measurements cover 20 seconds
of the healthy run. The slow run has only the combined capture timing.

Reapplying +400 with a fresh Host process and repeating the same source
switches also sustained 60 fps. All three windows recorded zero network
frame drops. The Client received 72.4–73.1 Mbps. The corresponding windows
at VBV 0 received 58.0–58.5 Mbps.

| Repeated +400 comparison | Host busy CPU cores | GPU busy | Client decoded fps | Client rendered fps | Mean Host processing |
| --- | ---: | ---: | ---: | ---: | ---: |
| Native | 4.96 | 31.2% | 59.99 | 59.38 | 8.58 ms |
| NvFBC | 4.84 | 38.6% | 60.01 | 59.43 | 17.68 ms |
| Native after returning from NvFBC | 5.43 | 30.8% | 59.98 | 59.00 | 18.03 ms |

The two 75-second Native traces recorded 4,496 and 4,492 fresh frame
intervals, averaging 16.67 and 16.68 ms. The longest intervals were 23.12
and 26.31 ms. None of the four 70-second Native control or repeat windows
at 0 and +400 contained a one-second reading below 55 decoded fps.
Median request-to-paint time moved
from 14.26 to 5.19 ms after reconnect, while the wait from GPU submission
to notification moved from 1.44 to 10.70 ms. Paint submission itself took
0.39 ms in both. The notification timing includes GPU completion and when
the GNOME main loop next checks it. These changes occurred with the same
VBV and frame rate. The slow session needs its own stage trace.

Across the two controlled repeats the Host used about 357 MiB more GPU
memory for Native. Relative whole-GPU utilization and total CPU use varied
between runs, with both sources sustaining the same frame rate. Flare used
3.94–4.06 CPU cores and the Client used 0.38–0.43 across those windows.

For 1.5.01 the Linux Host default is `nvenc_vbv_increase = 250`. Its
3.5-frame rate-control budget is 30% smaller than the five-frame budget
at +400. This is a deliberate midpoint between the tested +100 and +400
settings. The 623-frame quality measurements cover the values in the
table above. The installed Host initialized both H.264 and HEVC at +250.
Administrators can retain a one-frame budget with an explicit `0`.

The original sustained slowdown occurred before encoding. Both repeat
sequences sustained 5K60, including the return from NvFBC at +400.
Collect the per-stage timings during a recurrence before attributing the
delay to a particular part of the capture path.
