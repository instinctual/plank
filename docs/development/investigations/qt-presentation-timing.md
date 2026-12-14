# Qt playback timing

## What a queue drop measures

The desktop decoder hands the GUI a retained frame through a one-frame
mailbox. The GUI assigns it to the video item, then Qt synchronizes its scene,
draws the picture and submits the swap. A new picture can replace a waiting
one before scene synchronization even if the GUI drained every mailbox entry.
The Client counts a retained frame released without a primary-output swap as
a render drop. Only the first swap of a given frame advances the video clock.

On Ubuntu, the reported queue time starts after VA-API surface synchronization
and export. It excludes much of the hardware decode wait. Compare the stages
below before attributing an increase in queue time to added latency.

## How to compare builds

1. Keep the Host, Client, monitor, stream profile and playback segment fixed.
   The December 14, 2026 test used Native X11, a 5120×2160 desktop at 60 fps,
   HEVC 10-bit 4:4:4 and a repeating segment of about 26 seconds.
2. Use independent five-minute windows with both overlays hidden, the toolbar
   pinned alone, and the toolbar pinned with compact or expanded statistics.
   Record which layout is visible. Exclude partial measurement intervals at
   the boundaries. Divide summed render drops by summed decoded frames. Count
   network gaps, unrecovered FEC symbols and receive-queue overflow separately.
3. On the authorized test Client, observe timestamps and frame numbers only.
   Count mailbox submissions and drains, video item assignments, scene syncs
   and swaps. A sync interval containing two assignments can skip the first.
   A sync with no new assignment can redraw the previous picture. Check
   statistics and toolbar notifications, layout invalidations and layout
   passes preceding those events. Exclude trace startup and teardown.
4. Compare several full repeats using the received bitrate pattern to align
   the material. Keep the full five-minute result too. Record missing reports,
   scene changes and changes in Host timing. Instrumentation can affect timing.

## Expanded statistics on 1.8.1

In five minutes the Client decoded 17,993 pictures and skipped 105 (0.58%).
It presented 59.65 fps with no network gaps or receive overflows. The trace
recorded 297 statistics notifications, 2,092 layout invalidations, 455 layout
passes and 51 redraws of a previous frame. All 51 followed a layout pass
within 25 ms. In 49 cases a frame replacement followed within 8–24 ms.
This association motivated isolating changing numbers from the parent layout.
The [Qt Quick Test layout check](https://doc.qt.io/qt-6/qquicktest.html)
in the Ubuntu fixture exercises number changes before the next event loop turn.
Long text can still wrap when the window shrinks.

## Expanded statistics on 1.8.2

The first expanded pass used 1.8.2 on the same Ubuntu Client with the same
Host and clip. The trace saw statistics signals but no toolbar signals.
The saved pin setting was off. Keep this test separate from the
1.8.1 baseline with both overlays visible.

The Client recorded 41 queue drops in 17,946 decoded frames (0.23%) at
59.86 presented fps. There were no unrecovered video gaps or receive
overflows. During the independent timing trace all 296 updates arrived
within 1 ms of a video assignment. There were no layout invalidations,
layout passes or repeat draws. The trace starts after the probes attach
and omits startup and teardown. Its counts can differ slightly from the
application's reporting windows.

The immediately following five minutes had 53 queue drops in 17,903
decoded frames (0.30%) and seven missing network frames. The latter
occurred in an interval with zero queue drops. A second 75-second trace
in this window recorded 74 statistics updates, no layout passes and one
repeat draw about 815 ms after a panel update. The first pass met the
0.25% target. The longer observation did not sustain it.

## Pinned toolbar and expanded statistics

The repeat used the same five-minute protocol and clip on both versions.
The operator confirmed the expanded view. The 1.8.2 trace recorded 341
toolbar and 296 statistics notifications, with no visibility changes.
Every notification arrived within 2 ms of video assignment.

| Measurement | 1.8.1 | 1.8.2 |
| --- | ---: | ---: |
| Decoded frames | 17,993 | 17,948 |
| Queue drops | 105 (0.58%) | 130 (0.72%) |
| Presented fps | 59.65 | 59.57 |
| Mean video Mbps | 72.01 | 72.04 |
| Mean Host processing ms | 6.70 | 8.48 |
| Mean Client queue ms | 2.76 | 1.84 |
| Layout passes | 455 | 0 |
| Repeated draws | 51 | 0 |

Neither pass had missing video frames after FEC or receive overflow.
The independent 1.8.2 trace captured 125 skips. In every case a second
frame reached the video item before Qt synchronized the scene. Only one
skip occurred within 25 ms of a statistics notification.

Across eleven bitrate-aligned repeats, 1.8.2 had more skips in seven and
fewer in four. Its first minute had 36 drops and its last had 11, while
mean Host processing fell from 9.30 to 7.91 ms. The layout change removed
the observed redraws. This comparison did not demonstrate fewer dropped
frames. Varying Host timing makes it hard to isolate the remaining cause.

## Both overlays hidden on 1.8.2

The five-minute follow-up used the same live connection and repeating
footage. The pin setting was off. There were no visibility changes,
toolbar or statistics notifications, layout passes or repeated draws.
The Client counted 56 queue drops in 17,887 decoded frames (0.31%),
59.79 presented fps and no receive overflows. The independent trace
captured 53 skips, all when a second frame arrived at the video item
before Qt synchronized the scene.

Six network frames went missing in one reporting interval. There was
one queue drop in that interval. Excluding it and the two seconds on
either side left 52 queue drops (0.30%). The full result includes it.

Compared with the pinned toolbar and expanded panel on 1.8.2, all 11
bitrate-aligned repeats had fewer skips with both overlays hidden.
The mean Host processing times were 8.48 ms with both visible and
10.94 ms with both hidden. Only four hidden-pass reports were in the
7–10.1 ms range covering the visible pass. Alternate overlay states
over short intervals to reduce the effect of that timing variation
before attributing the difference to either overlay.

## Capture to swap submission

The Linux Host places a capture timestamp in the 90 kHz media clock and
reports processing time in tenths of a millisecond. At the Host transport
send boundary, subtract processing time and media time from the observed
send timestamp to recover the session epoch. Recheck that epoch throughout
the measurement and start again after a new transport connection.

At the Client, match `LiSubmitPlankVideoFrame` to the primary swap's
`PlankAvSync::publishVideoClock` by media timestamp, accounting for the
conversion to whole milliseconds. Exclude ambiguous matches. Separate
surface readiness, export, item assignment, scene synchronization and swap.
Check both machines' clocks before comparing absolute times. The tests
observed a few milliseconds of possible clock offset. Relative timings on
the same machine are more precise. Physical panel scan-out and input latency
require separate measurements.

Two 1.8.1 samples with both overlays hidden captured different timing regimes.
The Host and Client traces overlapped for each sample. Their boundaries were
slightly different. Use the cross-machine times as estimates.

| Measurement in ms | Slower sample | Faster sample |
| --- | ---: | ---: |
| Host capture to GPU copy start, mean | 8.25 | 2.64 |
| NVENC start to transport submission, mean | 5.27 | 5.12 |
| Client VA-API wait, mean | 10.26 | 10.13 |
| Video item to Qt sync, 95th percentile | 14.55 | 1.68 |
| Capture to Qt swap submission, median | 27.61 | 22.89 |
| Capture to Qt swap submission, 95th percentile | 41.96 | 24.50 |

The slower sample included 6,720 matched presentations. Frames waiting
under 2 ms from item assignment to sync averaged 27.38 ms from capture to
swap. Frames waiting at least 12 ms averaged 41.56 ms. A separate sample
with expanded statistics saw similar capture-to-swap times for frames that
waited under 2 ms and those that waited 2–6 ms. An early arrival can wait
longer for the same refresh. A missed refresh can cost nearly a full frame.

On the Host, the compositor's first two GPU readiness checks averaged
4.40 ms apart during a separate trace. The next gap averaged 1.08 ms.
The second check still found work pending. Measure GPU completion and
compositor scheduling independently before changing the retry interval.
Do not block the Shell event loop. These measurements do not establish
an end-to-end latency change relative to 1.8.0 or a result on Metal.

With the expanded panel on 1.8.2, a separate timing trace matched 4,982
of 4,983 presentations. The average wait from the video item to scene
synchronization was 8.14 ms. The median capture-to-swap estimate was
40.37 ms, with a 95th percentile of 41.12 ms. Within that same trace,
the 171 frames waiting under 2 ms averaged 25.09 ms from capture to swap,
and the 4,471 frames waiting 6–12 ms averaged 40.37 ms. Host processing
also averaged 7.50 and 14.56 ms in those groups. This is consistent with
missing a refresh. It does not establish that changing the panel caused
the delay. Similar long waits occurred before the panel changes.

## Native10 compositor handoff

Three follow-up traces matched 18,106 Client presentations to their Host
frame numbers on the same 60 Hz loop. The 1.8.0 Rocky Host ran GNOME Shell
40, Mutter 40.9 and NVIDIA 595.104.02. Both overlays were hidden on the
1.8.2 Ubuntu Client.

The [Mutter GLX backend](https://github.com/GNOME/mutter/blob/40.9/cogl/cogl/winsys/cogl-onscreen-glx.c#L879-L884)
reads the display counter after swapping buffers. The trace measured
the duration of [glXGetVideoSyncSGI](https://registry.khronos.org/OpenGL/extensions/SGI/GLX_SGI_video_sync.txt)
separately from the swap. It cannot distinguish GPU work from driver
synchronization inside that call.

In the first trace, all 7,621 Qt submissions matched a Host frame. Short
reads clustered in the same part of five successive repeats, for about
52 frames each. No video frames were lost after FEC during that trace.

| Measurement | Counter read under 1 ms | Counter read at least 1 ms |
| --- | ---: | ---: |
| Matched frames | 260 | 7,361 |
| Mean GLX swap call, ms | 0.008 | 0.007 |
| Mean display counter read, ms | 0.25 | 8.62 |
| Mean capture to ready message, ms | 2.05 | 10.43 |
| Mean NVENC start to transport submission, ms | 4.19 | 5.30 |
| Estimated mean capture to Qt submission, ms | 27.91 | 43.78 |

The counter read occurs inside the capture-to-ready interval. Across
all three traces, CUDA still reported work pending at the first check
after 17,470 of 17,479 long reads. A shorter timer on the Shell thread
would still have to wait for the counter read to return. The data do
not establish that moving the notification to another thread would
deliver the image earlier.

The first trace also had 12 sent frames without a matching primary swap.
Four were within one frame of a transition between short and long reads.
These transitions can change send spacing but do not explain every skip.
If a visible problem recurs, timestamp GPU completion independently of
the Shell loop before changing scheduling or buffering.

The GNOME screensaver separately triggered XShm fallback. On wake, the
Host verified the Mutter GPU source again in the same session. Exclude
fallback intervals from compositor measurements. The earlier five-minute
follow-up immediately after the first 1.8.2 expanded run included about
nine seconds of XShm at the end.
