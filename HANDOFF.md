# PLANK handoff

The desktop Host and Client are at **1.7.0** on `main`. PLANK Vision, the iPad and
native Mac pilots, Relay Setup and both Linux AVP relay services build from the
same repository. Vision and Setup have separate internal TestFlight builds.
The Linux AVP relay package has its own version.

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

The native Apple candidate on `avp-development` is at
`c7bfb08b9a2b82f9b4509249dac4f238e5f62e35`. Vision, iPad and the native Mac
pilot now require [VideoToolbox hardware HEVC 10-bit 4:4:4](docs/development/build/apple-native-builds.md#video-requirements).
They no longer build or ship FFmpeg. Two consecutive decoder restarts are
allowed. A successful picture resets the budget. Damaged input requests a
keyframe separately. The shipping Qt Clients, Hosts and relay are unchanged.
All five [native builds](https://github.com/instinctual/plank/actions/runs/48935316822)
passed the VideoToolbox and FFmpeg checks, including both device archives.
The Mac job passed 155 decoder recovery checks, 243 raw HID checks,
input overload tests and a loopback Host video test. Hardware playback
still needs verification. No TestFlight upload has been made from this branch.

Vision remembers the [window width](apps/apple-client/visionos-native/README.md#session-window)
per bookmark. It keeps the window open for explicit retries, validates the
saved Host key before sign-in, limits renewal during display startup and
reports presentation and audio failures. Only the latest decoded frame
waits for Metal. A restored window never signs in automatically.

The branch includes the [shared QUIC payload policy](https://github.com/instinctual/plank/actions/runs/48929591312)
from `f2306b919e3c0da16d181f0654425772e42739ab`. All 13 external pins below are unchanged.
Both [Qt desktop Clients](https://github.com/instinctual/plank/actions/runs/48929591248)
passed all 32 network checks, now included in each full build.
The iPad and native Mac pilots retain their previous fixed payload.

On each physical device, verify a live `xf44` stream and accurate color,
including the largest intended composite. Check a lost keyframe, sound,
input latency and pen alignment while resizing. The simulator can exercise
the interface without a compatible decoder. On the headset, resize two
different bookmarks, disable resizing and reconnect.
Verify independent widths, a switch to two unequal displays, Reset Window Size,
and visionOS Lock in Place. Check that closing the window ends the stream,
losing the stream offers an explicit retry, and no old image or input survives.
Verify [Settings → Network](apps/apple-client/visionos-native/README.md#network-settings)
and statistics on direct Wi-Fi and a VPN. Check automatic and manual limits
across a Host display change. Run the [paired headset checks](#hardware-checks-still-open)
and verify pen release and reattachment with a paired Relay. Compare a
brief headset removal with a longer sleep and an explicit window close.
Use Settings → Debug Overlays → Record video timing capture and compare
the app's last event with the Host's disconnect reason and timestamp.
Automatic resume after sleep remains a proposal.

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
