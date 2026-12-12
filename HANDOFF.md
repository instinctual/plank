# PLANK handoff

The desktop Host and Client are at **1.7.1** on `main`. PLANK Vision, the iPad
and native Mac pilots, Relay Setup and the Linux relay packages share **0.9.0**
from [the AVP version file](apps/avp-relay/VERSION). Advance this file and
[the Debian changelog](apps/avp-relay/debian/changelog) together for new AVP
deliveries. Vision and Setup have separate internal TestFlight build numbers.

The protected `macos-signing` and `vision-testflight` environments allow only
`main`. Maintainers can request signed Mac installers through the Hosted builds
workflow. [Signing instructions](docs/development/build/github-builds.md#macos-distribution-credentials)

## Build status and next work

The desktop takeover fix merged into `main` at `8160bcfc5d733e6269ffc957b01c062141445e16`.
The merge matches [the tested Client revision](https://github.com/instinctual/plank/commit/1584fc6df9e141bc5ab5d1d6588d66f87b056067).
Take Over starts highlighted. Tab and Shift+Tab move the highlight, Return or
keypad Enter activates the selection, and Escape cancels. Holding Return through
sign-in cannot confirm a takeover. Host identity changes still default to Cancel.
Both [desktop Client jobs](https://github.com/instinctual/plank/actions/runs/48925119396)
passed all 18 authentication tests offscreen. An installed session check remains
open. The Host, versions and 13 external pins are unchanged.

The PLANK Vision window and session changes were tested at
`4f3035343a37525ca642c86bc8b5deb83f298b94` on `avp-development`.
[Vision](apps/apple-client/visionos-native/README.md) opens the desktop on
successful **Sign In** or Return. Switching bookmarks cancels a pending
login. Disconnect clears the login. Restoring a window only restores its
bookmark and dimensions.

The approved bookmark and Settings designs use a shared native visionOS
form with fixed tabs. Bookmarks group Connection, Displays and Video.
Settings groups General, Network, Tablet Relay, Apple Pencil and Diagnostics.
General shows the version. Diagnostics shows the build number.
**Video** holds the capture source, exact encoding profile and starting
bitrate for each profile. Older bookmarks
keep H.265 10-bit 4:4:4 with NvFBC on Linux or ScreenCaptureKit on Mac.
The Mac Host supports one display at 60 fps. All three native apps require
[VideoToolbox hardware decoding](docs/development/build/apple-native-builds.md#video-requirements).
Only Vision checks its bookmark with the desktop Client's encoded test
frames before sign-in. The iPad and native Mac pilots keep their existing
profile. All three run without FFmpeg.

The [session toolbar](apps/apple-client/visionos-native/README.md#session-toolbar)
uses the desktop FEC calculation and device presentation callbacks. It starts
collapsed, remembers the pin, and folds after six seconds when unpinned with
no open panel. **Show Bookmarks** reopens the browser while connected.
Closing the browser leaves the stream open.

Only the streaming window asks visionOS to hide the system close button and
window bar once video arrives. **Move or Resize Window** restores both.
**Done** ends a move. A corner drag ends adjustment when released and saves
the width per bookmark. If visionOS rejects resizing, the move bar and
**Done** remain available. The toolbar pin has no effect on the system bar.

Only Vision opts into [sleep recovery](protocol/vision-sleep-resume.md).
A live stream requests a fresh picture. If it times out, a one-use ticket in
memory allows up to five minutes for recovery without resubmitting a password.

- The [toolbar checks](https://github.com/instinctual/plank/actions/runs/48945544302)
  passed the presentation, bitrate, loss, idle, pin and focus tests.
  The [profile checks](https://github.com/instinctual/plank/actions/runs/48942416129)
  passed all six source and profile combinations, bookmark persistence,
  both Mac video contracts, wake ordering, expiry and cancellation.
- All five [window control checks and builds](https://github.com/instinctual/plank/actions/runs/48946334170)
  passed, including the Vision and iPad archives, both simulators and the
  Mac pilot. The native tests cover showing the system controls while moving,
  a rejected resize, a stale completion and hiding after a completed resize.
- [Rocky Host and desktop regressions](https://github.com/instinctual/plank/actions/runs/48938456260)
  passed at `16707613aef84e0a9868b00f40988d321950b5b8`. The verified Host RPM
  is in `artifacts/packages/candidates/1.7.0-avp-development/linux/`.
  Its SHA-256 is `a63448169987d2658dd07a6dd6aa091723a9bdf35fa5c73091ce8f82e5e19eb8`.
- [Mac Host](https://github.com/instinctual/plank/actions/runs/48939917165)
  passed at `ffcdf10781269720a0cc4fd6a5911c0d6fb098f7`. The test used real
  TLS and QUIC with a simulated display. It verified timeout, restoration,
  one successful exchange, rejection of replay and explicit disconnect.
  No Host candidate has been installed for headset acceptance.

Vision uses the [shared QUIC payload policy](https://github.com/instinctual/plank/actions/runs/48929591312)
from `f2306b919e3c0da16d181f0654425772e42739ab`. All 13 external pins below are unchanged.
Both [Qt desktop Clients](https://github.com/instinctual/plank/actions/runs/48929591248)
passed all 32 network checks, now included in each full build.
The iPad and native Mac pilots retain their previous fixed payload.

On a headset with each updated Host, try Sign In and Return separately.
Check that rejected credentials, a duplicate submit and changing bookmarks
during sign-in never start an unintended stream. Compare short removal,
a sleep longer than the QUIC timeout, five-minute expiry and a deliberate
disconnect. Test replacement by another Client. Use **Record video timing
capture** to compare the last app event with the Host's disconnect time.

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
Test [automatic and manual MTU](apps/apple-client/visionos-native/README.md#network-settings) over direct
Wi-Fi and a VPN. Complete the [paired Relay checks](#hardware-checks-still-open).

The [desktop jobs](https://github.com/instinctual/plank/actions/runs/48904529295),
[native Apple matrix](https://github.com/instinctual/plank/actions/runs/48904529194),
[relay](https://github.com/instinctual/plank/actions/runs/48904529273) and
[scheduled compiler cleanup](https://github.com/instinctual/plank/actions/runs/48908783299)
passed on main at `132972b563688ade6ebf348cfc15a31a27bf814d`. Rocky restored the new
FFmpeg cache on both subsequent builds.

All four [desktop builds](https://github.com/instinctual/plank/actions/runs/48909904864)
passed at `0bb649c7fc51549289a0fafc801d1fd4572c7efc`.
[Development builds](docs/development/build/github-builds.md#fast-development-builds)
run focused checks with read-only caches and produce no packages. Use the
full Client jobs for the takeover suite. See the
[job timings](docs/development/reviews/build-time-review.md#desktop-development-checks).
Standalone transport and Vulkan qualification remain outstanding.

Contributor signing branches and the PR comment build command have been
retired. Deferred dependency PRs are
[FFmpeg](https://github.com/instinctual/plank/pull/44#issuecomment-7635771861)
and [NVENC headers](https://github.com/instinctual/plank/pull/45#issuecomment-7635774181).

## Desktop and relay builds

The Linux packages and unsigned macOS Host and Client builds passed at
`29f2ed64dca63d25e13aef5ec0dc9b03baa9181f`. A separate Rocky job built the Host from
scratch with dependency and compiler caches disabled. That RPM and the Ubuntu DEB
are in `artifacts/packages/releases/1.7.0/linux/`. Both SHA-256 checks passed.
[Desktop builds](https://github.com/instinctual/plank/actions/runs/48868480209) ·
[Clean Rocky build](https://github.com/instinctual/plank/actions/runs/48868476980)

| Installer | SHA-256 |
| --- | --- |
| `plank-client_1.7.0_amd64.deb` | `bff9d189717ce24442094a3ce951b4b2444f0ded9bd8706691e0bd80bd39bc76` |
| `plank-host-1.7.0-1.el9.x86_64.rpm` | `570811324f868386d0cd1296a2e40a141d7e7672114aad0962cc3028e86df054` |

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

Both AVP relay 0.6.9 packages from the desktop build commit passed clean install
checks on Ubuntu 26.04 amd64 and Debian 13 arm64. The managed and drawing suites
passed 37 and 26 tests respectively. A reinstall over the previous Ubuntu 0.6.9 package retained
both identities, synthetic client approvals, permissions and a custom bind address.
[Relay checks and packages](https://github.com/instinctual/plank/actions/runs/48868480442)

## Native Apple clients and Setup

All five native Client targets and three Relay Setup targets passed at
`3019b20c178148603bf0332983d52fa3bd00ce81`. The native Mac pilot passed 99 local
control and fullscreen checks and received Host video over loopback. The Setup
Mac harness passed 27 tests, including registration and both pairing vector
fixtures. The other jobs built the visionOS and iPadOS apps for devices and
simulators. [Native clients](https://github.com/instinctual/plank/actions/runs/48872306811) ·
[Relay Setup](https://github.com/instinctual/plank/actions/runs/48872306956)

The two relay services share nine pairing and TCP files. The native clients and Setup
share the Swift registration request and receipt. Management and drawing keep
their own identities, approvals and wire protocols. Changes to TestFlight delivery
alone run policy checks. [Shared source](apps/avp-relay/shared/) ·
[Native build recipe](apps/apple-client/scripts/apple-native/README.md)

## Last signed Mac desktop packages

The Apple Silicon Host and Client **1.6.16** PKGs were signed, notarized, stapled and
accepted by Gatekeeper. Both were built from
[`934352c29`](https://github.com/instinctual/plank/commit/934352c29d9a5596b80a5eb74c14cf4045ce3be3)
with SDK 27 or newer for macOS 26.7+. The installers and verified manifest are in
`artifacts/packages/releases/1.6.16/`.

| Package | SHA-256 | Build artifact |
| --- | --- | --- |
| macOS Host | `d66056b0bf4af9278b6998cb89ebf57c3cfaf8c3af53b193d9e8f347bf4a7fc8` | [Host PKG](https://github.com/instinctual/plank/actions/runs/48861026250/artifacts/16562802380) |
| macOS Client | `5764820bd30d351261bdaabd401337e661ad2617be8fb00e131b1a0c853f9ef4` | [Client PKG](https://github.com/instinctual/plank/actions/runs/48861045825/artifacts/16564126451) |

The Host includes PR #39 and the bounded display-restoration correction. The prior
1.6.15 installer hashes, Linux startup recovery results and 150 Mbps
transport measurements remain in the [archived checkpoint](https://github.com/instinctual/plank/blob/925a514b673a5d862d9184ded21c2f12773374a4/HANDOFF.md).

## Vision, Setup and relay packages

- Apple confirmed **PLANK Vision 0.1.0 (30.1)** and **Relay Setup 0.6.9 (49.1)** were available to their internal groups from `e37647bd89ad09af9bd4086e40ae927cadc29187`. The Setup workflow reported a 404 after upload. The membership check subsequently confirmed both builds, and the verifier now checks the group's build list. Both apps use the protected `main` ref for TestFlight delivery. [Vision build](https://github.com/instinctual/plank/actions/runs/48848081923) · [Setup build](https://github.com/instinctual/plank/actions/runs/48848066255) · [Delivery guide](docs/development/build/apple-native-builds.md)
- The retained **0.6.9** relay installers in `artifacts/packages/releases/0.6.9/` came from `94ef912de98a300c2ed1c850192895726b12f18e`. The earlier Ubuntu upgrade from 0.6.8 preserved the two service identities, approvals, permissions and custom binding. [Original packages](https://github.com/instinctual/plank/actions/runs/48839226350) · [Relay installation](apps/avp-relay/docs/complete-relay-installation.md)

## Hardware checks still open

- With an already-paired headset and relay, upgrade the relay, confirm prior enrollment in Setup, draw with pressure over Bluetooth and the network, reconnect, and draw across the two-display seam in Vision. [Dual-display plan](docs/development/plans/vision-dual-display.plan)
- For each Mac desktop product, test the identical signed PKG on 26.7 and 27. Chris owns 26.7 validation. Exercise headless reconnect and physical-display disconnect, sleep and wake. [macOS acceptance](docs/development/plans/macos26-host-backport.md)
- On Rocky/Ubuntu, the outstanding Tangent checks cover controls and feedback on each genuine Element panel, unplugging one during use of another, disconnect and takeover. The optional USB/IP driver requires separate provisioning on the target workstation. [Tangent qualification](docs/development/plans/tangent-panel-forwarding.plan) · [Rocky installation](docs/releases/template.md#install-or-upgrade-the-rocky-linux-9-host)

Use the [acceptance criteria](docs/development/acceptance-criteria.md) for installed
streaming, input and media qualification. Intel NUC Gen11 remains excluded
from hardware acceptance. Preserve Terminal and active development sessions on
the authorized Mac. Private deployment records and test captures
remain outside Git. Previous release records and paused investigations are in the
[prior handoff](https://github.com/instinctual/plank/blob/925a514b673a5d862d9184ded21c2f12773374a4/HANDOFF.md).
