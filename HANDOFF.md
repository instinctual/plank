# PLANK handoff

All PLANK applications share **1.7.3** from [packaging/VERSION](packaging/VERSION).
The [relay changelog](apps/avp-relay/debian/changelog.in) takes its version from the same file.
Vision and Setup have separate TestFlight build numbers.

The protected `macos-signing` and `vision-testflight` environments allow only
`main`. Maintainers can request signed Mac installers through the Hosted builds
workflow. [Signing instructions](docs/development/build/github-builds.md#macos-distribution-credentials)

## Build status and next work

The first shared build is [`cf27b07490755985fd14ceb7021a1570f02d1adb`](https://github.com/instinctual/plank/commit/cf27b07490755985fd14ceb7021a1570f02d1adb)
on `main`. The version change selected all nine products. Native apps no
longer have a version override. The relay builder renders the first Debian
changelog entry in its temporary source tree and verifies the installed
version. PLTR stays at v1. Wire compatibility is independent of the product
release. All 13 external revisions below are unchanged.

**Development pair** · PLANK Vision Dev and PLANK AVP Relay Dev 1.7.2 (21)
from `914cb0172a7a645d58691b3dfeb824ccc3f79b4b` were signed and verified
on the headset. The [paired Xcode configuration](docs/development/build/apple-native-builds.md#incremental-vision-development)
keeps each app’s private keys separate and isolates Dev registration from
TestFlight. Swift checks passed for both native pilots, both registration
namespaces, relay trust, tablet input and network settings. The new shared
version distinguishes the Linux installer from the previous 1.7.2 package.

Vision Dev 1.7.2 (10) from
[`f1776a10b5766ced83256bbdcf1cc8ad700b7e56`](https://github.com/instinctual/plank/commit/f1776a10b5766ced83256bbdcf1cc8ad700b7e56)
passed a headset login from the Linux greeter. The Host first changed the
display layout, then switched to the user desktop. The same window continued
automatically about three seconds after the switch notice. Check **Close Window**
with the browser open and the system close button with just the desktop visible.

[Native build 110.1](https://github.com/instinctual/plank/actions/runs/49074343278)
passed for Vision, iPad and the Mac pilot at
`d4d08c564d358f6c7ef1fba0824c07d02244001a`. The [unsigned Mac pilot](https://github.com/instinctual/plank/actions/runs/49074343278/artifacts/16660100082)
has SHA-256 `2fd97931c3e187f8a5dc7ca4af11ae4386c71cdd9ffa411a4f81446c2ae11431`.
[Relay Setup](https://github.com/instinctual/plank/actions/runs/49073834505)
and [all four desktop builds](https://github.com/instinctual/plank/actions/runs/49073834236)
passed at the application merge `57b28d590cf66b00911e71dbfaab30e5314f837b`.
No TestFlight upload or public release was requested.

The installed TestFlight builds below predate the candidate. The headset apps
and Linux relay packages were built from
[`1f79c1b9e8d720a27020123c2379637c542cbb17`](https://github.com/instinctual/plank/commit/1f79c1b9e8d720a27020123c2379637c542cbb17)
on `main`. Both Apple receipts confirmed `INTERNAL_ONLY`, `VALID`,
membership in the app's internal group and `IN_BETA_TESTING`.
The archive hashes below match the inputs to the protected signing jobs.

| Internal TestFlight app | Build | Archive SHA-256 |
| --- | --- | --- |
| PLANK Vision | [100.1](https://github.com/instinctual/plank/actions/runs/49043238869) | `565ab5fad7981c8fd01f4a7c1a84316286ac196fc854e05f067991c2de566170` |
| PLANK AVP Relay | [70.1](https://github.com/instinctual/plank/actions/runs/49043241593) | `24f496498d1d0b81ecc1fb2bcced8a566c9346df6915a47604e302d56153b67a` |

**External TestFlight** · Apple received [Vision 64.1](https://github.com/instinctual/plank/actions/runs/48958901217)
for beta review on 2026-12-12. Its last recorded state was
`WAITING_FOR_BETA_REVIEW`. Vision 76.1 is eligible for a later review.
Keep the pending submission in place and verify external access separately.

[Linux relay 1.7.3](https://github.com/instinctual/plank/actions/runs/49074343287)
at `d4d08c564d358f6c7ef1fba0824c07d02244001a` passed package and clean
installation checks on both architectures. The ARM64 upgrade retained both
service identities, approvals and network settings. Both packages and the
Mac pilot are in `artifacts/packages/releases/1.7.3/`.

| Relay package | SHA-256 |
| --- | --- |
| [Debian ARM64](https://github.com/instinctual/plank/actions/runs/49074343287/artifacts/16658834487) | `34decdd966230ff43cddc4e992502210c1ffeda47605223de806ef15d56ce8c3` |
| [Ubuntu AMD64](https://github.com/instinctual/plank/actions/runs/49074343287/artifacts/16659711193) | `ccb5f7203a8dbf310599a7910ace904761f5e15e9a4cbca6eef32a03503c978c` |

**Tablet checks** · With the Wacom on USB, no Bluetooth adapter and no
Ethernet, Dev 19 found the approved relay over the local USB link. Both
**Pen → Connect Wacom** and automatic attachment from the bookmark delivered
hover, pressure and matched tip events with Setup closed. The Linux changes
ran temporarily. Recheck on an installed package after a cold boot.

Dev 21 learned the Bluetooth adapter for the previously registered network
relay while keeping both saved addresses. Confirm **Bluetooth** in Vision’s
Pen menu, pressure and clicks with the Wacom on USB, then reconnect with
Setup closed. Test Bluetooth on both links separately. Keep the existing
approval. See the [drawing handoff](apps/avp-relay/docs/plank-drawing-handoff.md).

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
1.7.1 test Host. The old 0.9.1 candidate folder was retired. Use the
[1.7.2 catalog](#shared-build-catalog) for current downloads.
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
The native clients apply the 1344-byte automatic ceiling to the selected Host's
measured Apple tunnel route. Verify **Tunnel** and the negotiated payload
on Tether, then compare a direct Wi-Fi connection. Other active tunnels
must not affect a direct connection.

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

## Shared build catalog

The [desktop workflow](https://github.com/instinctual/plank/actions/runs/48955553987)
built the Linux installers and passed unsigned checks for both macOS products.
The table records verified mainline builds, including the latest relay
installers and unsigned Mac pilot. Check `artifacts/packages/releases/1.7.2/manifest.json`
for files available in this checkout. The Mac Host installer below is signed.

| File | Bytes | SHA-256 |
| --- | ---: | --- |
| `linux/plank-avp-relay_1.7.2_amd64.deb` | 595,898 | `f64c56203884a33a7d9acb0da0323331c22c15afe47495b7b168352b696ab400` |
| `linux/plank-avp-relay_1.7.2_arm64.deb` | 513,360 | `431f7d79217966db956f9cbbc4541c24d057bfda4835be1f4dd12c705ce3e3dd` |
| `linux/plank-client_1.7.2_amd64.deb` | 15,135,552 | `8fe99cabb9c867a7e1a77a4ec99da526d38640ffdef34df0717f116b4f7b4047` |
| `linux/plank-host-1.7.2-1.el9.x86_64.rpm` | 5,506,024 | `fae42a3e14e40bd5528c232ab7523437291cb50d53d1212797d99fb26a78ee60` |
| `macos/plank-host_1.7.2_arm64.pkg` | 6,645,142 | `1f8e3ace5230e3b7cbaa98ac322a3ac28dab14da67d10c88ab27a1d838dae2c8` |
| `macos/plank-native-macos-1.7.2-main-101.1-unsigned.zip` | 7,969,382 | `f9f239b933bb90f82d03cbf794ef5f0f94041617a90e040534ad80fc0c4a472d` |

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

[Native build 101.1](https://github.com/instinctual/plank/actions/runs/49043239384)
verified all three clients on the same source as TestFlight. The following
unsigned artifacts are for build verification. Install Vision 100.1 for
the headset test. All 13 external revisions above are unchanged.

| Unsigned artifact | SHA-256 |
| --- | --- |
| [Vision device archive](https://github.com/instinctual/plank/actions/runs/49043239384/artifacts/16646002859) | `64cbf86e62c48318640963c07ed3ada797758987b90b8b33fbe0f38fe3c6e886` |
| [iPad device archive](https://github.com/instinctual/plank/actions/runs/49043239384/artifacts/16646695040) | `d2006a3bc156fcec1f7598b17323189bda4c2a02e2252427c9d729a6aaffa81a` |
| [Mac pilot ZIP](https://github.com/instinctual/plank/actions/runs/49043239384/artifacts/16646576122) | `f9f239b933bb90f82d03cbf794ef5f0f94041617a90e040534ad80fc0c4a472d` |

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

The [1.7.2 Mac Host](https://github.com/instinctual/plank/actions/runs/49022899542/artifacts/16638032006)
was built from `d0db48d1115314a2e4f3d00499f94a47c538a166` on `main`.
Signing, notarization, stapling and Gatekeeper passed. The downloaded PKG
matched the runner checksum and the arm64, 26.7 minimum and restart metadata.
It includes session recovery. Installation and headset testing remain open.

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
