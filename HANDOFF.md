# PLANK handoff

All PLANK applications share **1.7.8** from [packaging/VERSION](packaging/VERSION).
The [relay changelog](apps/avp-relay/debian/changelog.in) takes its version from the same file.
Vision and Setup have separate TestFlight build numbers.

The protected `macos-signing` and `vision-testflight` environments allow only
`main`. Maintainers can request signed Mac installers through the Hosted builds
workflow. [Signing instructions](docs/development/build/github-builds.md#macos-distribution-credentials)

## Build status and next work

### PLANK 1.7.8 on main

Built from [`9b5ef84e637e87bf344473a958054c60dc837c5e`](https://github.com/instinctual/plank/commit/9b5ef84e637e87bf344473a958054c60dc837c5e).
The 13 external revisions in the [shared build catalog](#shared-build-catalog)
are unchanged. The Ubuntu and macOS Clients use Qt 6.10.2. Host and relay
behavior is unchanged.

**[Wake PC](docs/user/client-interface.md#workstations-and-bookmarks)** ·
The launcher names the selected bookmark while sending. After
the relay accepts the request, the notice stays for five seconds and fades
over 250 ms. Normal polling updates the message if the workstation comes
online. Errors stay visible until dismissed.

Both the [development checks](https://github.com/instinctual/plank/actions/runs/49183791010)
and the builds from main tested the empty TCP request, relay errors, status
updates, a second request during the fade and manual dismissal. The Qt
preview used simulated bookmarks to check scrolling, long names, clicks
over a row and closing the launcher. No real workstation was woken.

**Next check** · On Ubuntu and macOS with Wake PC enabled by policy, select
an authorized offline bookmark. Confirm the message names that bookmark
and the row shows Online only when the Host answers.

### Current desktop packages

The [desktop build](https://github.com/instinctual/plank/actions/runs/49185412610) passed the Ubuntu, Rocky and
unsigned Mac checks. The [Mac Client](https://github.com/instinctual/plank/actions/runs/49185412977) and
[Mac Host](https://github.com/instinctual/plank/actions/runs/49185417089) passed signing, notarization, stapling and
Gatekeeper for Apple Silicon on macOS 26.7 or later. Installed sessions
still need testing on both 26.7 and 27.

[Native Apple clients](https://github.com/instinctual/plank/actions/runs/49185412615) built Vision, the iPad pilot
and the native Mac pilot at **123.1**. [Relay Setup](https://github.com/instinctual/plank/actions/runs/49185412674)
built at **82.1**. Xcode 27.1 and Rust 1.99.1 produced the three native clients
with SDK 27.0 for Vision and Mac and SDK 27.1 for iPad. Archive and executable
hashes matched the build receipts. The [Linux relay packages](https://github.com/instinctual/plank/actions/runs/49185412731) passed clean
installation and removal on Ubuntu AMD64 and Debian ARM64. There was no
TestFlight upload, installation on user hardware or GitHub release.

All seven files passed checksum and source verification in
`artifacts/packages/releases/1.7.8/`. The native Mac ZIP is the pilot.
Use the signed Client PKG for the standard desktop app. Build receipts and
the Ubuntu Qt report are in `artifacts/qualification/1.7.8/`. The separate
PipeWire and Wayland fixtures passed. The software graphics driver lacks
external memory and semaphore support, so live GPU handoff remains untested.

| File | Bytes | SHA-256 |
| --- | ---: | --- |
| `linux/plank-avp-relay_1.7.8_amd64.deb` | 599,824 | `e0e8072231ff8bc34b503abf1f78c90d57a9ee2cd9e13d58a6d90357b756e94c` |
| `linux/plank-avp-relay_1.7.8_arm64.deb` | 516,912 | `a6b8512b0a710c60f9fc9fb2942324b01c8d57a5b2a9210b99a623245f09ec8a` |
| `linux/plank-client_1.7.8_amd64.deb` | 15,140,208 | `b9bf826523867cf6f89b4c883e56a20e9596f6cf6d71aa70317ba570fa0e9ca6` |
| `linux/plank-host-1.7.8-1.el9.x86_64.rpm` | 5,505,632 | `190e71843e30395f5d4457fae92ac56b8ebd1a7ecd0c8b33aa56604c6be1529f` |
| `macos/plank-client_1.7.8_arm64.pkg` | 71,162,146 | `eb7fa6802f1926c6d4e4bca53915dea693158c6c768837853b9f7129c15e525e` |
| `macos/plank-host_1.7.8_arm64.pkg` | 6,652,418 | `52ad682af6fbf0ec6e44201908fa3202210c0fcfb2a4490b13139e1b7b68a6e2` |
| `macos/plank-native-macos-1.7.8-main-123.1-unsigned.zip` | 8,104,148 | `3277d54c79389d6f69b9d7287b7fd968563f2cb5df2711e4199225fde4630f39` |

### Internal TestFlight 1.7.7

The 1.7.7 builds use [`f67c740a7925bd8a98b174fdfe4fab8a664653a9`](https://github.com/instinctual/plank/commit/f67c740a7925bd8a98b174fdfe4fab8a664653a9)
on `main`, including [PR #49](https://github.com/instinctual/plank/pull/49)
and the desktop and native Apple follow-ups. The 13 external revisions below
are unchanged.

On 2026-12-13 both receipts and App Store Connect
confirmed `INTERNAL_ONLY`, `VALID`, membership in the respective internal
groups and `IN_BETA_TESTING`. Neither build has an external group or beta
review. The hashes cover the device archives before signing.

| App | Build | Archive SHA-256 |
| --- | --- | --- |
| PLANK Vision | [121.1](https://github.com/instinctual/plank/actions/runs/49157489352) | `ac5126bb0a51d1a98e5400a858bd8a85030d83fafd0bad0c10f209abc34ccaaa` |
| PLANK AVP Relay | [81.1](https://github.com/instinctual/plank/actions/runs/49157491863) | `2cffcb4f43c2b13b64a18bf0545cd6e6d4669e4ea7b46494c498744c16aabb73` |

The [1.7.7 package catalog](https://github.com/instinctual/plank/blob/e739194dc63ec56cc8a544cdc99811c66ef696e4/HANDOFF.md#current-desktop-packages)
records the previous installers, checksums and verification runs.

**Mac display readiness**

The desktop and native Apple clients show **Preparing workstation display…**
after a Mac Host returns a temporary 503. They reuse the same setup token
with a one-second pause and a 30-second retry budget. The Qt clients also
cover the initial topology read. A request in progress can finish later.
Media negotiation and stream launch remain outside this loop. A replacement
worker can still require a fresh sign-in.

Both Qt clients passed the Cancel button, Escape, shutdown, time limit and
takeover tests. The Mac Host passed restoration and headless reconnect tests
with a simulated display. The shared Apple HTTPS fixture verified one
sign-in, two display requests and one launch. It also checked that expired
tokens, conflicts and failures at negotiation or launch stop the attempt.
No Host or protocol changes are required.

On a Mac with physical screen mirroring enabled, reconnect during display
restoration. Check that a transient 503 on the same worker needs only one
sign-in. Test Cancel and Quit during the wait, then confirm that another
active session still requires explicit takeover. Repeat a headless reconnect.

### Earlier internal TestFlight 1.7.6

Both apps shipped to their internal groups from
[`cdaf08632dbca73d4e4e465ac61b2671752cb446`](https://github.com/instinctual/plank/commit/cdaf08632dbca73d4e4e465ac61b2671752cb446)
on `main`. On 2026-12-13 App Store Connect and both delivery receipts confirmed
`INTERNAL_ONLY`, `VALID`, group membership and `IN_BETA_TESTING`. External
testing remains on the previous submissions. The hashes cover the device
archives before signing. Verification records are under
`artifacts/qualification/1.7.6/<run-id>/`.

| App | Build | Archive SHA-256 |
| --- | --- | --- |
| PLANK Vision | [119.1](https://github.com/instinctual/plank/actions/runs/49150318209) | `2af28c88ee83802d0b2e97d3347bb046bee4ae2e5e47d7fb2a6bec036540bcbf` |
| PLANK AVP Relay | [79.1](https://github.com/instinctual/plank/actions/runs/49150320352) | `7755d8c114b59dceecd85e90f3f1e8ca4e07cfdf6f68d747015e5053100586f6` |

On the headset, verify automatic Wacom registration and pen input with
Setup closed. Compare **Video → PLANK QUIC MTU** with the Host's agreed
payload on a tunnel, a direct route and a manual limit.

### Candidate checks for 1.7.6

The [native Apple checks](https://github.com/instinctual/plank/actions/runs/49149262829)
passed for Vision, iPad and the native Mac pilot at **1.7.6 (118.1)** with
the [MTU display correction](https://github.com/instinctual/plank/commit/f4c2dfac5df5c029e3065baf96e553619c3e68fe).
The updated native build receipts are in the
`49149262829/` subdirectory of the qualification folder below.

All six workflows for the original 1.7.6 candidate passed at
[`6aecf64374a973b0b817dcdd69c9062931c5cc9e`](https://github.com/instinctual/plank/commit/6aecf64374a973b0b817dcdd69c9062931c5cc9e).
The 13 external revisions below are unchanged. The
[desktop checks](https://github.com/instinctual/plank/actions/runs/49145460137)
produced a Rocky RPM and Ubuntu DEB. Both macOS desktop products passed
unsigned compilation and tests. The two Linux relay packages, desktop
Linux packages and native Mac pilot ZIP are verified in
`artifacts/packages/candidates/1.7.6-relay-automatic-drawing/`.
The package manifest and checksums match the installers. The matching
build receipts are under `artifacts/qualification/1.7.6-relay-automatic-drawing/`.
The ARM64 relay passed a reboot check. See the
[relay handoff](apps/avp-relay/HANDOFF.md) for Apple builds and remaining
hardware tests.

### Earlier 1.7.5 builds

All nine products were built from [`22e08b0d08e1046ef308f6662ea301fd4338ade5`](https://github.com/instinctual/plank/commit/22e08b0d08e1046ef308f6662ea301fd4338ade5)
on `main`. The [1.7.5 catalog](#shared-build-catalog) includes four desktop
installers, both Linux relay packages and the native Mac pilot. The 13
external revisions below are unchanged. The relay still uses PLTR v1.
The original headset builds were internal only. For external testing use
the builds below. No public release was created.

**Development pair** · PLANK Vision Dev and PLANK AVP Relay Dev 1.7.2 (21)
from `914cb0172a7a645d58691b3dfeb824ccc3f79b4b` were signed and verified
on the headset. The [paired Xcode configuration](docs/development/build/apple-native-builds.md#incremental-vision-development)
keeps each app’s private keys separate and isolates Dev registration from
TestFlight. Swift checks passed for both native pilots, both registration
namespaces, relay trust, tablet input and network settings. Those checks
used Linux relay 1.7.3.

Vision Dev 1.7.2 (10) from
[`f1776a10b5766ced83256bbdcf1cc8ad700b7e56`](https://github.com/instinctual/plank/commit/f1776a10b5766ced83256bbdcf1cc8ad700b7e56)
passed a headset login from the Linux greeter. The Host first changed the
display layout, then switched to the user desktop. The same window continued
automatically about three seconds after the switch notice. Check **Close Window**
with the browser open and the system close button with just the desktop visible.

**Internal TestFlight 1.7.5** · Both delivery receipts confirm `INTERNAL_ONLY`,
`VALID`, membership in the configured internal group and `IN_BETA_TESTING`.
The hashes identify the device archives before signing. Dev and TestFlight use
separate approvals.

| App | Build | Archive SHA-256 |
| --- | --- | --- |
| PLANK Vision | [112.1](https://github.com/instinctual/plank/actions/runs/49079484947) | `68fd29ed790fba51e0a897a1a18bf0543e45df66f4104f15b1b15c0c655f9f79` |
| PLANK AVP Relay | [74.1](https://github.com/instinctual/plank/actions/runs/49079488393) | `7594863b4a0a920d82e84be986e45deecd223f8b781a5323693a2d1672788be3` |

**External TestFlight 1.7.5** · Both replacement uploads use
[`94f42fce4f7cffe1393ac3f13c22552a2e5d4128`](https://github.com/instinctual/plank/commit/94f42fce4f7cffe1393ac3f13c22552a2e5d4128)
on `main`, including PR #48. The previous internal-only uploads remain
unchanged. Both new delivery receipts report `APP_STORE_ELIGIBLE` and
`VALID`. App Store Connect confirmed assignment to each requested external
group, automatic notification and `WAITING_FOR_BETA_REVIEW` on 2026-12-12.
Verify approval and external access before announcing availability.

| App | Build | Archive SHA-256 |
| --- | --- | --- |
| PLANK Vision | [115.1](https://github.com/instinctual/plank/actions/runs/49081855848) | `bf0ae964ad440fea37cd1579d2d975edb7356df45733289afed6f791151252bd` |
| PLANK AVP Relay | [76.1](https://github.com/instinctual/plank/actions/runs/49081858195) | `60f092fe96baecbbd65895c626970e43e5fb5941af4d07b59868683e5ddc5496` |

[Vision 64.1](https://github.com/instinctual/plank/actions/runs/48958901217)
is a separate 1.7.2 review. It was still queued at the last check.
For future uploads, [request external eligibility](docs/development/build/apple-native-builds.md#external-headset-testers)
per app. The default remains internal only.

[Linux relay 1.7.5](https://github.com/instinctual/plank/actions/runs/49078725300)
passed clean installation and upgrade checks on Debian ARM64 and Ubuntu
AMD64. Both packages include the Bluetooth startup fix.

**Tablet checks** · With the Wacom on USB, no Bluetooth adapter and no
Ethernet, Dev 19 found the approved relay over the local USB link. Both
**Pen → Connect Wacom** and automatic attachment from the bookmark delivered
hover, pressure and matched tip events with Setup closed. The Linux changes
ran temporarily. Recheck on an installed package after a cold boot.

Dev 21 learned the Bluetooth adapter for the previously registered network
relay while keeping both saved addresses. The operator reported that the
pen appeared to work with the 1.7.3 relay after the Bluetooth startup fix.
On the new candidate, verify the Bluetooth route in **Pen**, pressure, tip clicks and a
reconnect with Setup closed. Keep the existing approval. See the [drawing handoff](apps/avp-relay/docs/plank-drawing-handoff.md).

On the headset, check the fitted Settings and bookmark sheets, the bottom
window bar during streaming, **Show Desktop** and **FPS → Open in Window**.
See the [hardware checks](#hardware-checks-still-open).

### Tablet relay

The relay uses its shared software version for HELLO and retains PLTR v1.
The [drawing service](apps/avp-relay/drawing/README.md) suspends a lost
tablet. Reattachment requires a fresh generation, descriptors and Host
acknowledgement. A new desktop endpoint still performs its initial reset.
Bluetooth drawing runs independently of management. Setup can read status
and cancel a pending registration during drawing. New registration returns
busy. The management build no longer produces a second drawing executable.

A local one-minute socket test at 240 Hz on the earlier candidate delivered
all 14,400 simulated reports and 1,200 reverse packets while 80 status calls
timed out.
Median wait was 0.158 ms and p95 was 0.417 ms. These numbers cover only
the simulated Linux bridge. All 27 drawing suites passed AddressSanitizer
and UndefinedBehaviorSanitizer. The five reader, queue, enrollment, TCP
and Bluetooth tests each passed 100 repetitions.

Setup checks up to four network services at a time, retires outdated probes,
and limits diagnostic repaints while keeping the full report history for
the last 256 samples. It closes a management connection once per operation.

[Earlier verification](https://github.com/instinctual/plank/blob/a06f4d61b9d1ada222475b1c7697903be74d211e/HANDOFF.md)
covers the original 0.9.1 candidate, internal 0.9.0 builds and the installed
1.7.1 test Host. The old 0.9.1 candidate folder was retired. See the
[current package catalog](#current-desktop-packages).
[Installed desktop keyboard acceptance remains open](https://github.com/instinctual/plank/actions/runs/48925119396).

### Native Apple clients

Vision, iPad and native Mac use the [shared editor and browser](apps/apple-client/shared/Views/).
When adding a bookmark, enter the address first. A hostname suggests its
first label. An IP address needs a manual name. Editing the name stops
suggestions, and editing a saved address preserves its name. Check both
Return and the confirmation button, including a change that closes a
logged-in session.

**Wake PC** defaults off in each app. Find it under Vision **Settings →
General**, iPad **Client Options** or native Mac **Settings**. Only manual
offline bookmarks qualify. Earlier addresses without origin tracking count
as manual. Check that discovery, online Hosts and identity warnings never
offer wake. Try a wake request with an accepting relay and a rejecting
relay. Check that acceptance fades after five seconds, failures stay visible,
and the bookmark still reports **Online** when the Host responds.

**Remove Bookmark** requires confirmation. In Vision check both the detail
header menu and the saved row menu. The editor has no removal control.
Check a duplicate endpoint, the active desktop's removal lock and cancellation.
The saved window width should disappear only for the removed bookmark. The
Host key is independent of the bookmark list.

The visible browser polls public [Host status](protocol/host-version.md)
once per endpoint per cycle, with a single retry for a previously reachable
Host. It never enrolls a key, sends sign-in details or saves session names.
Check session ownership and optional names on both Host platforms.

### PLANK Vision behavior

Vision 76.1 reported a certificate error as Offline on a previously working
bookmark. The server-info request now supplies the PLANK trust delegate
explicitly. A rejected certificate shows **Certificate Error**. The hosted
tests exercise valid and refused TLS, key identity, redirects, response
limits and a loopback wake service.

[All three native clients](apps/apple-client/README.md) open the desktop on
successful **Sign In** or Return. With both fields initially empty, a
simultaneous fill can submit once. Apple reports field changes, so separate
updates require manual confirmation. Check Passwords on hardware with
and without an unlock. Confirm that partial fills, a background transition
and bookmark changes never trigger a submission. Disconnect clears the
login. Restoring a window only restores its bookmark and dimensions.

The approved bookmark and Settings designs use a shared native visionOS
form with fixed tabs. Bookmarks group Connection, Displays and Video.
Both sheets request a fitted 840 × 650 point presentation. The two-display
diagram uses 120 points including its vertical padding. Check the full
Desktop row at 4096 × 2160 plus 1024 × 2160 with standard text size.
The single-display preview retains its original size. Settings groups
General, Network, Tablet Relay and Apple Pencil. General contains workstation
audio, keyboard type, **Log video performance** and the version and build.
Vision leaves display timing to visionOS at every stream rate.
Vision defaults to 60 fps. Linux bookmarks accept 1–60 fps, and saved rates
above 60 normalize to 60 on load. Mac Hosts still require 60 fps.

**Show Desktop** brings the existing desktop forward.
**Video** holds the capture source, exact encoding profile and starting
bitrate for each profile. Older bookmarks keep H.265 10-bit 4:4:4 with NvFBC on Linux or ScreenCaptureKit on Mac.
The Mac Host supports one display at 60 fps. All three native apps require
[VideoToolbox hardware decoding](docs/development/build/apple-native-builds.md#video-requirements).
All three use the desktop Client's encoded test frames to check the exact
profile in hardware before sign-in. Each client uses the same Metal
renderer and distinguishes Linux RGB identity from Mac full-range BT.709.
None of the three links FFmpeg.

The [session toolbar](apps/apple-client/visionos-native/README.md#session-toolbar)
uses the desktop FEC calculation. FPS counts distinct frames successfully
rendered by Metal. Only the optional timing log uses drawable presentation
timestamps. Verify both the toolbar and Performance during headset playback.
The toolbar starts
collapsed, remembers the pin, and folds after six seconds when unpinned with
no open panel. **Show Bookmarks** reopens the browser while connected.
Closing the browser leaves the stream open. **FPS → Open in Window** opens
one movable Performance window using the toolbar counters. Disconnecting
dismisses it. **Video** shows frame counts, decoder and network route.

Only the desktop scene requests hidden system controls at startup. On the
headset, the bottom bar still appeared on connection and could be used to
position the window. **Move or Resize Window → Done** hid it without a
resize. Releasing a dragged corner also hid it. Vision saves the new width
per bookmark. A disconnected desktop requests visible controls. If visionOS
rejects resizing, the move bar and **Done** remain available. The toolbar
pin has no effect on the system bar.

All three clients share [session recovery](protocol/vision-sleep-resume.md).
A surviving stream requests a fresh picture after sleep. **Waiting for
Workstation** allows up to five minutes for recovery in the same window.
The Host must advertise `PlankSleepResume=1` and return a ticket at launch.
After successful redemption, a focus change defers the launch within the
remaining setup deadline, at most 30 seconds. Disconnect, denial, changed
identity or expiry ends recovery. Recovery never submits a password.
On Linux, the initial display change and the subsequent transition from
the login screen to the desktop each allow one renewal within the same
45 seconds. The second step requires an authenticated greeter, a recent
switch notice, a real close and a different video-ready worker on the
same pinned Host. An expired login, a takeover or a changed identity
cannot use that path.

- The [toolbar checks](https://github.com/instinctual/plank/actions/runs/48945544302)
  passed the timing, packet loss, idle, pin and focus tests.
  The [profile checks](https://github.com/instinctual/plank/actions/runs/48942416129)
  passed all six source and profile combinations, bookmark persistence,
  both Mac video contracts, wake ordering, expiry and cancellation.
- All five [window control checks and builds](https://github.com/instinctual/plank/actions/runs/48946334170)
  passed, including the Vision and iPad archives, both simulators and the
  Mac pilot. The native tests cover showing the system controls while moving,
  a rejected resize, a stale completion and hiding after a completed resize.
- The Rocky Host is installed on the test workstation. After reboot it
  started at the graphical sign-in screen and advertised
  `PlankSleepResume=1`. The running binary matched the verified RPM.
  Hardware checks with the updated headset build remain open.
- [Mac Host](https://github.com/instinctual/plank/actions/runs/48939917165)
  passed at `ffcdf10781269720a0cc4fd6a5911c0d6fb098f7`. The test used real
  TLS and QUIC with a simulated display. It verified timeout, restoration,
  one successful exchange, rejection of replay and explicit disconnect.
  The Mac Host still needs an installed session check.

All three clients use the [shared QUIC payload policy](https://github.com/instinctual/plank/actions/runs/48929591312)
from `f2306b919e3c0da16d181f0654425772e42739ab`. All 13 external pins below are unchanged.
Both [Qt desktop Clients](https://github.com/instinctual/plank/actions/runs/48929591248)
passed all 32 network checks, now included in each full build.
On Vision 1.7.5 the Host confirmed a 1344-byte payload while the toolbar
also displayed the tunnel interface MTU of 2800. The 1.7.6 display fix
keeps the interface reading in diagnostics. On the updated headset build,
check **Video → PLANK QUIC MTU** against the Host's agreed payload. Expect
**1344 bytes** on that automatic tunnel route. Check direct Wi-Fi and a
manual limit separately. An unrelated VPN should leave a direct route alone.

On a headset with each updated Host, interrupt the network during active
use long enough to end the transport. Restore it and verify video, input
and audio in the same window. Repeat with Disconnect during the wait.
Try Sign In and Return separately.
Check that rejected credentials, a duplicate submit and changing bookmarks
during sign-in never start an unintended stream. Compare short removal,
a sleep longer than the QUIC timeout, five-minute expiry and a deliberate
disconnect. Test replacement by another Client. Use **General → Logging →
Log video performance** to compare the last app event with the Host's
disconnect time.

Verify that each profile produces correct color or explicitly fails the
hardware check. Compare the Pencil reference image, lost keyframe recovery,
sound, pen alignment and input latency. Check unequal displays on Linux,
window width per bookmark, drag completion and Lock in Place. On a headset,
move the pointer along the bottom of Flame and click and drag through the
former window bar area. Test both toolbar pin states, mouse and Wacom.
Verify that the system controls stop taking focus, return during adjustment
and remain available in the browser. Check moving followed by Done, closing
from the restored bar and input after popover dismissal. Test live bitrate
acknowledgements, Show Bookmarks and Settings with gaze and a keyboard.
Check the left and right form edges on every page. Move Performance beside
the desktop, check input focus and Wacom continuity, close it and reopen
it, then disconnect with the window open.
Test [automatic and manual MTU](apps/apple-client/visionos-native/README.md#network-settings) over direct
Wi-Fi and a VPN. Complete the [paired Relay checks](#hardware-checks-still-open).

The [compiler cleanup](https://github.com/instinctual/plank/actions/runs/48908783299)
and [build-speed checks](https://github.com/instinctual/plank/actions/runs/48909904864)
passed. The earlier [clean Rocky build](https://github.com/instinctual/plank/actions/runs/48868476980)
was for the 1.7.0 series.

[Development builds](docs/development/build/github-builds.md#fast-development-builds)
run focused checks with read-only caches and produce no packages. Use the
full Client jobs for the takeover suite. See the
[job timings](docs/development/reviews/build-time-review.md#desktop-development-checks).
Standalone transport and Vulkan qualification remain outstanding.

Contributor signing branches and the PR comment build command have been
retired. Deferred dependency PRs are
[FFmpeg](https://github.com/instinctual/plank/pull/44#issuecomment-7635771861)
and [NVENC headers](https://github.com/instinctual/plank/pull/45#issuecomment-7635774181).

## PR #48 playback comparison

Use the [signed 1.7.5 Mac Host](https://github.com/instinctual/plank/actions/runs/49080423834/artifacts/16662920016)
from [`29ec9690c24ea9a8276a56221d1315b7088455eb`](https://github.com/instinctual/plank/commit/29ec9690c24ea9a8276a56221d1315b7088455eb)
on `main` for the next timing comparison. It includes [PR #48](https://github.com/instinctual/plank/pull/48)
and the analyzer correction for zeroed samples. The [signing run](https://github.com/instinctual/plank/actions/runs/49080423834)
verified the 26.7 target, notarization, stapling and Gatekeeper. The package
contains the eight new trace columns. The signed job passed 100 transport
unit tests. No Host was installed.

[Transport qualification](https://github.com/instinctual/plank/actions/runs/49080426449)
passed on Linux and Mac. The Linux run exercised both timing features,
including delayed ordering after repair, missing timestamps and retries
after a short buffer. The [native builds](https://github.com/instinctual/plank/actions/runs/49080407537)
passed. The separate unsigned Mac pilot build 114.1 is under
`artifacts/packages/runs/49080407537/releases/1.7.5/macos/`.

The comparison PKG and the baseline have the same name. The baseline stays
in the [shared catalog](#shared-build-catalog). The comparison is stored in
`artifacts/packages/runs/49080423834/releases/1.7.5/macos/` and has SHA-256
`8d5425a99099047343dcff686f119494072c7294ad83712c1eff23cbb338df02`.

Use the same clip and settings for both runs. The timestamps record when
Quinn released its buffer references. Packing and discarding can both cause
a release. For a paired analysis, use a Client that exports the per-frame
[timing CSV](protocol/plank-transport/README.md#optional-packet-timing).
The standard native apps still use the ordinary receiver. The first internal-only
uploads predate PR #48. The external uploads include it.

## Shared build catalog

The [desktop workflow](https://github.com/instinctual/plank/actions/runs/49078725218)
built both Linux installers and passed the unsigned Mac checks. The
[Mac Host](https://github.com/instinctual/plank/actions/runs/49078755668) and [Mac Client](https://github.com/instinctual/plank/actions/runs/49078758238)
passed signing, notarization, stapling and Gatekeeper checks for macOS
26.7 or later. Installed session checks remain open. Verify the files with
`sha256sum -c SHA256SUMS` in `artifacts/packages/releases/1.7.5/`.

| File | Bytes | SHA-256 |
| --- | ---: | --- |
| `linux/plank-avp-relay_1.7.5_amd64.deb` | 598,150 | `408578c5d096b2f633927de8624dd6bd5e39a786a8bcb5779e5e78b050c5f170` |
| `linux/plank-avp-relay_1.7.5_arm64.deb` | 515,352 | `3222be2786b365e7160b6852b18c81c2da1cf604661aa4f4e5e4bd430103d3a2` |
| `linux/plank-client_1.7.5_amd64.deb` | 15,133,676 | `b516c2cc2aa7f732ef0a75b87b139bfb2d5f48d0049ea81ccea8cabc7ee2c43b` |
| `linux/plank-host-1.7.5-1.el9.x86_64.rpm` | 5,506,405 | `4f44ed0a3e72bf43217400b33d8a148842de4348b47f54245670f3f7382a88d9` |
| `macos/plank-client_1.7.5_arm64.pkg` | 71,149,139 | `5939e40633a31123ead70d7d5bfe67b13c7b22220b879c3e364a04dcc0baf68f` |
| `macos/plank-host_1.7.5_arm64.pkg` | 6,646,424 | `9a39072b8de1e3033e6efc1eff5172beebe8dfdd843010e71ea843a416dcd28e` |
| `macos/plank-native-macos-1.7.5-main-111.1-unsigned.zip` | 8,081,516 | `d5c682dcf3b83a9ab5454f99e8c77abf897b777b8d488b23c3247d793d4dfe34` |

<details>
<summary>External Git revisions for these builds, including nested dependencies</summary>

```text
920c097ffa742e2968290f15d4dde6693aec02e5  apps/client/qmdnsengine/qmdnsengine
546895a93a29062bb178367b46c7afb72da9881e  apps/host/linux/third-party/Simple-Web-Server
76c070aa057b590b75343e848f8b98b03c496572  apps/host/linux/third-party/build-deps/third-party/FFmpeg/FFmpeg
ca4ece43971296ea761ab4d80425b2bdc142db71  apps/host/linux/third-party/build-deps/third-party/FFmpeg/Vulkan-Headers
6e44707543b06978419e7e702f32aed9f6928b0f  apps/host/linux/third-party/build-deps/third-party/FFmpeg/Vulkan-Loader
e844e5b26f46bb77479f063029595293aa8f812d  apps/host/linux/third-party/build-deps/third-party/FFmpeg/nv-codec-headers
e552f7c9f00cd0cf24764a37d0905935b3d2c188  apps/host/linux/third-party/doxyconfig
d52eafe3e9303399fda15661f3d7bb8fe3d7eabc  apps/host/linux/third-party/doxyconfig/doxygen-awesome-css
52eb8108c5bdec04579160ae17225d66034bd723  apps/host/linux/third-party/googletest
f9d91e1d29b7473f58e43acde4579da4e56c4abe  apps/host/linux/third-party/lizardbyte-common
b87f7e4e1dcd8a31c9a550cd7702b7420d89efac  apps/host/linux/third-party/lizardbyte-common/third-party/doxyconfig
24c4f966e375ed92e9805e075177d34a9849a43e  apps/host/linux/third-party/lizardbyte-common/third-party/doxyconfig/doxygen-awesome-css
f8d7d77c06936315286eb55f8de22cd23c188571  apps/host/linux/third-party/lizardbyte-common/third-party/googletest
```

</details>

All desktop builds read the Rust channel from `rust-toolchain.toml`. The Rocky
Host uses NVENC with SDK 13.0 headers under the NVIDIA 595 driver policy.
The Rocky Host and Qt Clients use FFmpeg 9.0.3. The macOS Host uses Apple media
frameworks. Embedded changelog edits select both Qt Clients. Changes to the
shared macOS configuration parser select both Mac desktop products.

## Native Apple clients and Setup

[Native build 111.1](https://github.com/instinctual/plank/actions/runs/49078725233)
verified all three Apple clients. [Relay Setup](https://github.com/instinctual/plank/actions/runs/49078725249)
passed device, simulator and Mac checks. These unsigned artifacts use
the same source as the [internal builds](#build-status-and-next-work).

| Unsigned artifact | SHA-256 |
| --- | --- |
| [Vision device archive](https://github.com/instinctual/plank/actions/runs/49078725233/artifacts/16660564693) | `9e0ba6c06b2d7f31f57c36fe4aba62fcd45c5859e4d63644783df6bc39ddf412` |
| [iPad device archive](https://github.com/instinctual/plank/actions/runs/49078725233/artifacts/16661128485) | `83cc6aa7ed48147e339ec5d2f1559fd9c89bfa4da8fefd011208bc0860be152c` |
| [Mac pilot ZIP](https://github.com/instinctual/plank/actions/runs/49078725233/artifacts/16661627837) | `d5c682dcf3b83a9ab5454f99e8c77abf897b777b8d488b23c3247d793d4dfe34` |

The shared tests cover bookmark ownership, removal, relay responses and
timeouts, credential fills and Cargo discovery. In Vision, check that
**Disconnect** replaces **Connect** only on the active bookmark, including
during recovery. Its header also offers **Show Desktop**. Check the system
bar on a second connection in the same window and after a disconnect.
The [development build](docs/development/build/apple-native-builds.md#incremental-vision-development)
can run alongside TestFlight with independent bookmarks.

The [shared Host identity checks](https://github.com/instinctual/plank/actions/runs/49022361849)
passed for the three native apps at `f3ab001bf8b78e69f36b6dd399077b9a7417d91e`.
Each app remembers the machine key per endpoint in its own local store.
All three verify it before sign-in and share the replacement prompt.
The Mac Host can change its desktop certificate within that identity.
QUIC still checks the exact session certificate. An older Vision bookmark
that saved a Mac desktop key may require one verified replacement.
Test a real login-to-desktop handoff and both choices in the changed-key
prompt on each applicable device.

Relay Setup grants drawing access. Vision verifies the identity and uses saved
keys on reconnect. The separate drawing pairing screen is gone. Native tests
cover migration, approval cancellation, network and Bluetooth selection,
Pencil packets, shortcut ownership and sleep expiry. The Opus decoder and
playback queue passed 245 checks with sanitizers.

The [native workflow](docs/development/build/apple-native-builds.md#ordinary-builds)
builds Vision and iPad for devices plus the Mac pilot when shared code changes.
Vision source or test edits and TestFlight use the headset archive and shared
checks. Mac-only edits run the Mac job. iPad-only edits select the iPad
archive and its checks. A missing baseline selects all three clients.
Use `scope=vision` with `testflight=false` for an unsigned check,
`scope=simulator` for the Vision simulator or `scope=full` to also include
the iPad simulator. Relay Setup runs its own visionOS simulator build.

The native clients restored verified libraries. Setup restored its new
libsodium cache on the device, simulator and Mac test targets. In the
[85.1 baseline](https://github.com/instinctual/plank/actions/runs/49026332495),
the build and archive steps compiled 79 Vision and 77 iPad Swift sources
twice. The 89.1 device jobs compiled directly into each archive and linked
once. The Mac pilot builds alongside its tests. Keep signing and transport
outputs out of the dependency cache.

The two relay services share nine pairing and TCP files. Native drawing clients
and Setup share registration validation and Bluetooth stream handling. Management and drawing keep
their own identities, approvals and wire protocols. Changes to TestFlight delivery
alone run policy checks. [Shared source](apps/avp-relay/shared/) ·
[Native build recipe](apps/apple-client/scripts/apple-native/README.md)

## Last signed Mac desktop packages

See the [current package catalog](#current-desktop-packages) for both installers.
The older packages below remain available for comparison.

For the [PR #47](https://github.com/instinctual/plank/pull/47) playback comparison,
use the [signed Mac Host](https://github.com/instinctual/plank/actions/runs/49061915402/artifacts/16653589655)
from `43317411bf2b0f098c299442f184eafdde9f043f` on `main`. The
[signing run](https://github.com/instinctual/plank/actions/runs/49061915402)
used SDK 27.0 and Rust 1.99.1 with the 13 external revisions listed above.
The 98 transport tests, encrypted loopbacks, package checks, notarization,
stapling and Gatekeeper passed. The downloaded arm64 executable targets
macOS 26.7 and contains the three new sender timing fields.

Both installers have the same name and version. The comparison PKG is
`artifacts/packages/runs/49061915402/releases/1.7.2/macos/plank-host_1.7.2_arm64.pkg`
(6,646,395 bytes, SHA-256 `1745b2c42922e0f4d791e3a4b4270005587789f70b3189d7a00c596150e957f4`).
The [rollback PKG](https://github.com/instinctual/plank/actions/runs/49022899542/artifacts/16638032006)
from `d0db48d1115314a2e4f3d00499f94a47c538a166` remains in the
[shared build catalog](#shared-build-catalog). No Host was updated.

Chris owns the 26.7 playback comparison. Match consecutive frame IDs at
the same playback settings and compare [sender intervals](protocol/plank-transport/README.md)
with receive and presentation intervals. Installed checks on 26.7 and 27
and the dedicated Mac performance test remain open. The first local Linux
loopback timed out on a large frame. The comparison passed on both the PR
and its base. Strict Clippy reported the same three rustls deprecations on both.

The earlier signed Apple Silicon pair used SDK 27 or newer for macOS 26.7+
at [`934352c29`](https://github.com/instinctual/plank/commit/934352c29d9a5596b80a5eb74c14cf4045ce3be3).

| 1.6.16 package | SHA-256 | Build artifact |
| --- | --- | --- |
| macOS Host | `d66056b0bf4af9278b6998cb89ebf57c3cfaf8c3af53b193d9e8f347bf4a7fc8` | [Host PKG](https://github.com/instinctual/plank/actions/runs/48861026250/artifacts/16562802380) |
| macOS Client | `5764820bd30d351261bdaabd401337e661ad2617be8fb00e131b1a0c853f9ef4` | [Client PKG](https://github.com/instinctual/plank/actions/runs/48861045825/artifacts/16564126451) |

The Host includes PR #39 and the bounded display-restoration correction. The prior
1.6.15 installer hashes, Linux startup recovery results and 150 Mbps
transport measurements remain in the [archived checkpoint](https://github.com/instinctual/plank/blob/925a514b673a5d862d9184ded21c2f12773374a4/HANDOFF.md).

## Hardware checks still open

- Check hardware decode and color on all three native Apple devices with
  both Host platforms. Compare automatic MTU on direct and tunnel routes.
  Verify network loss, sleep during recovery and intentional disconnect.
  On Mac, check both windows and USB Wacom capture with each Client.

- Compare Bluetooth and direct network drawing with a concurrent status request.
  Test a USB interruption during a stroke and verify the tool, tip, pressure
  and Linux input device identity after reconnecting. Verify discovery with
  more than four network relays and a changed Bonjour service.
- With an already-paired headset and relay, upgrade the relay, confirm prior enrollment in Setup, draw with pressure over Bluetooth and the network, reconnect, and draw across the two-display seam in Vision. [Dual-display plan](docs/development/plans/vision-dual-display.plan)
- For each Mac desktop product, test the identical signed PKG on 26.7 and 27. Chris owns 26.7 validation. Exercise headless reconnect and physical-display disconnect, sleep and wake. [macOS acceptance](docs/development/plans/macos26-host-backport.md)
- On Rocky/Ubuntu, the outstanding Tangent checks cover controls and feedback on each genuine Element panel, unplugging one during use of another, disconnect and takeover. The optional USB/IP driver requires separate provisioning on the target workstation. [Tangent qualification](docs/development/plans/tangent-panel-forwarding.plan) · [Rocky installation](docs/releases/template.md#install-or-upgrade-the-rocky-linux-9-host)

Use the [acceptance criteria](docs/development/acceptance-criteria.md) for installed
streaming, input and media qualification. Intel NUC Gen11 remains excluded
from hardware acceptance. Preserve Terminal and active development sessions on
the authorized Mac. Private deployment records and test captures
remain outside Git. Previous release records and paused investigations are in the
[prior handoff](https://github.com/instinctual/plank/blob/925a514b673a5d862d9184ded21c2f12773374a4/HANDOFF.md).
