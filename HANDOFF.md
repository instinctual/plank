# PLANK handoff

Read `AGENTS.md` and the relevant build runbook first. This is the current
checkpoint; private deployment data stays outside Git. Earlier detailed results
are preserved in [the preceding checkpoint](https://github.com/instinctual/plank/blob/af3b5e2d/HANDOFF.md),
the focused plans and the artifact catalog.

After the signed 1.6.16 macOS test build, the shared Host and Client
[package version](packaging/VERSION) advanced to 1.7.0 for the consolidated repository.

## Consolidated macOS packages for 1.6.16

The Apple Silicon desktop Client and Host were built from the same
[main commit](https://github.com/instinctual/plank/commit/934352c29d9a5596b80a5eb74c14cf4045ce3be3)
on the hosted SDK 27+ runners. Both installers specify macOS 26.7 or newer.
Apple accepted notarization, the stapled tickets validated, and Gatekeeper
accepted both PKGs. The downloaded installers and their checked manifest are
in `artifacts/packages/releases/1.6.16/`.

| Installer | Bytes | PKG SHA-256 |
| --- | ---: | --- |
| [Host](https://github.com/instinctual/plank/actions/runs/48861026250/artifacts/16562802380) | 6,601,218 | `d66056b0bf4af9278b6998cb89ebf57c3cfaf8c3af53b193d9e8f347bf4a7fc8` |
| [Client](https://github.com/instinctual/plank/actions/runs/48861045825/artifacts/16564126451) | 71,145,632 | `5764820bd30d351261bdaabd401337e661ad2617be8fb00e131b1a0c853f9ef4` |

The Host includes [PR #39](https://github.com/instinctual/plank/pull/39) and
the [bounded-restoration correction](https://github.com/instinctual/plank/commit/67d12997c28c1d5bc1cc99d7e9d303e422b30c08).
The headless reconnect and stalled-restoration tests passed. Installed
headless reconnect and physical-display disconnect, sleep and wake remain
for hardware qualification.

## PLANK Vision and the native Apple clients

[PLANK Vision](apps/apple-client/visionos-native/) owns the two-display,
one-window layout. Native Mac and iPad pilots, their [shared Swift and C
sources](apps/apple-client/shared/), the shipping transport ABI and the
[AVP tablet relay](apps/avp-relay/) build from one PLANK commit. The Linux
services and headset Setup app retain their own identities and releases.
Native builds prohibit first-party Git fetches after checkout. The private
network relay and Wake Agent remain separate products.

Apple reports both builds from `e37647bd89ad09af9bd4086e40ae927cadc29187`
as `VALID` and `IN_BETA_TESTING` in their respective internal groups.
[PLANK Vision 0.1.0 (30.1)](https://github.com/instinctual/plank/actions/runs/48848081923)
passed all five native builds. The native Mac bridge negotiated a session with a
loopback Host and received video. [Relay Setup 0.6.9 (49.1)](https://github.com/instinctual/plank/actions/runs/48848066255)
passed its Mac harness, device archive and simulator checks. Its workflow
reported HTTP 404 after upload. A separate read from Apple confirmed group
membership and availability for both builds. Commit `f758f820c` verifies the
group's build list before assigning and tolerates temporary missing records.
The [delivery checks](https://github.com/instinctual/plank/actions/runs/48855277345)
pass all 182 CI policy tests. Only `main` is authorized in the TestFlight
environment. See the [internal delivery guide](docs/development/build/apple-native-builds.md).

The Ubuntu amd64 and Debian arm64 relay packages in
`artifacts/packages/releases/0.6.9/` were built from main at
`94ef912de98a300c2ed1c850192895726b12f18e` and verified by SHA-256.
Both passed clean installs. An Ubuntu upgrade from the archived 0.6.8 release
preserved both service identities, client approvals, permissions and the custom
binding. A fresh clone passed with external PLANK Git fetches blocked.
[Relay packages](https://github.com/instinctual/plank/actions/runs/48839226350) ·
[Desktop product checks](https://github.com/instinctual/plank/actions/runs/48848043923) ·
[Relay installation](apps/avp-relay/docs/complete-relay-installation.md)

When paired hardware is available, check that Setup recognizes the existing
enrollment, draw with pressure over Bluetooth and the network, reconnect, and
cross the seam between the two Vision displays.

## Unified product repository

PLANK builds the Rocky Host and both desktop
Clients from tracked source at their existing paths. The macOS Host was already
in PLANK. Independent clean clones initialized just qmdnsengine for the Client,
or all ten direct Rocky dependencies and their recursive pins for the Host.
The package version, codecs, platform targets and signing policies carry forward.

The import merge `1cd58b349` carries 4,218 Host commits and 5,183 Client commits.
The import check compared every parent, author, committer and timestamp. Shipping
sources and licenses match the original public tips. Only repository metadata,
test checkout commands and documentation differ between the product directories
and those tips. The publication check covered the imported history. [Source
provenance and upstream updates](docs/development/dependency-maintenance.md)

At `07e8af5ccd046b041114dae63d1403f7054985f8`, the
[four hosted product builds](https://github.com/instinctual/plank/actions/runs/48740557653)
passed. Rocky produced the RPM, Ubuntu produced the DEB, and both unsigned
macOS builds passed on SDK 27. The [privacy gate](https://github.com/instinctual/plank/actions/runs/48740557573)
and a clean public shallow clone passed. This source move has build qualification;
it did not introduce a new signed release or an installed-session test.

The consolidated checkout produced the same 13 dependency cache keys as the
previous layout under identical runner paths and toolchains. Restoring a prepared
Rocky FFmpeg tree rebinds its copied Git pointer to the recorded upstream commit.
Both CBS patches verified on a relocated fixture; tampering with another file
failed validation. The [Native10 checks](https://github.com/instinctual/plank/actions/runs/48740584240),
[Vulkan and transport checks](https://github.com/instinctual/plank/actions/runs/48740588594)
and [X11 clipboard regressions](https://github.com/instinctual/plank/actions/runs/48740557589) passed.

Apple-native work has moved into [apps/apple-client](apps/apple-client/).
The prior pilot checkpoints are recorded in the native section above.
The macOS Host contributor signing registry continues to use its existing refs.

The desktop transport and its native probes use Rustls 0.23.48. The four
desktop builds, QUIC handshake tests and three Rocky 150 Mbps loss runs passed
on the update. The dependency guide tracks Quinn's handshake API follow-up.
[Rustls PR](https://github.com/instinctual/plank/pull/40)

The Rocky recipe no longer fetches AMD AMF. GoogleTest stays at 1.17.0 and
receives future upgrade proposals. Routine updates skip the WebAssembly-only
`kywasmtime` dependency. Rocky and both desktop Clients use FFmpeg 9.0.3.
Revisit the next signed 9.0.x release together and repeat hardware codec
qualification. [Open FFmpeg PR](https://github.com/instinctual/plank/pull/44)
The [NV codec headers proposal](https://github.com/instinctual/plank-host-linux/pull/15)
remains deferred under the supported NVIDIA driver policy.

## Dependency consolidation on main

At parent `9e03f246d6364987777dbaff2d652182c68cd42a`, PLANK contains Kymux and the shared wire
headers. The [Linux Host](https://github.com/instinctual/plank-host-linux/commit/eb051fbb1231f4149d55f4d2d338e7ebd005f50d)
contains its build recipes and Linux virtual input backend. The
[desktop Client](https://github.com/instinctual/plank-client/commit/a8393533089b295f222997637cd5d5cd06642eda)
contains its C streaming core. Both consume the same protocol constants.
A compiled comparison checked all 71 migrated desktop constants, the 30 used
by the Rocky Host, and nine live Client structure sizes against the previous
revisions. The wire values and sizes matched. [Import provenance and maintenance](docs/development/dependency-maintenance.md#integrated-source-origins)

Parent `cd3e6d48425a22c9ce3856e902c2997ada0f4d29` built the Rocky RPM and
Ubuntu DEB and passed both unsigned macOS product builds on SDK 27. CI passed
the virtual HID backend and Host input fixtures, Client input queues and Qt
session tests, Native10 components, Vulkan, and Linux/macOS transport checks.
No package from this branch has installed hardware or live-session acceptance.
[Four product builds](https://github.com/instinctual/plank/actions/runs/48725602475)
· [Vulkan and transport](https://github.com/instinctual/plank/actions/runs/48725630275)
· [Native10](https://github.com/instinctual/plank/actions/runs/48725634725)

## Mainline installers for 1.6.15

All four installers were built from `587272c2c23db4016bbba921374df823362d0e20`.
Their product source and dependency pins match the qualified candidate described below.
The packages and checksum manifest are staged in `artifacts/packages/releases/1.6.15/`.
The protected signing runs produced one Apple Silicon PKG per product for macOS 26.7
and newer. Apple accepted both for notarization. Stapled ticket validation, Gatekeeper
assessment and the downloaded-package SHA-256 checks all passed.

| Installer | Size in bytes | SHA-256 | Build |
| --- | ---: | --- | --- |
| Rocky Host | 5,496,442 | `f2b3b88d3a4abcdbaec9a0b92d2a430e60428f66a25bc5c9076b73435a48b979` | [Linux](https://github.com/instinctual/plank/actions/runs/48617045801) |
| Ubuntu Client | 15,137,480 | `3b27b60eedd61303568c26a44d3947f6004fb19364ed5fde73b4964e26e59064` | [Linux](https://github.com/instinctual/plank/actions/runs/48617045801) |
| macOS Host | 6,593,105 | `215b62cbbcf704984807f40f3fb826ae8eb8f64e7a8ce7d37ce3f372dd2621e1` | [Signed Host](https://github.com/instinctual/plank/actions/runs/48618313532) |
| macOS Client | 71,137,840 | `9ae7ea0944ceb6863c4c87885cec8147d2ebb4913d5d0ca58993284272ea93c5` | [Signed Client](https://github.com/instinctual/plank/actions/runs/48618319051) |

On the Rocky test workstation, reinstalling the same 1.6.15 candidate with
`host.conf` absent restored the full packaged template. After site overrides and
a reboot, local discovery advertised both capture sources and NVENC within 18 seconds.
The LAN check also passed, and the Host retained its TLS identity. Installed session
acceptance for the signed Mac packages on 26.7 and 27 is still open.
[Diagnosing an incomplete Rocky Host configuration](docs/development/build/release-build-runbook.md#rocky-host-shows-offline-after-a-configuration-change)

## Transport and media qualification for 1.6.15

The Rocky Host, Ubuntu Client and macOS Client use the signed FFmpeg 9.0.3 release at `76c070aa057b590b75343e848f8b98b03c496572`. The Mac Host uses Apple's media frameworks. The build dependencies also carry Vulkan Loader and Headers 1.4.370. All 53 Vulkan loader checks passed. The NVIDIA headers remain at Video Codec SDK 13.0.19 for the supported 595.104.02 driver. [FFmpeg update](https://github.com/instinctual/plank-build-deps/pull/7) · [Vulkan update](https://github.com/instinctual/plank-build-deps/pull/6) · [Pending NVIDIA headers](https://github.com/instinctual/plank-build-deps/pull/8)

All four product builds passed at parent `e4cddfb5426f338d7d22aebbdc4b18af6b8a8f9e`. It pins Linux Host `05d568d5880ec76200f919f66ce9001ce17c051b`, Client `2222d3f0a97460e1b4bec803eb57bbdd6e89c758`, Kymux `e4542d4f0eef0f11fa98da9efccffff85514da91` and Host build dependencies `45a2606cb2b03f6e5a93dfbc9cd018d2a305d795`. The Rocky RPM, Ubuntu DEB and their SHA-256 manifest are in `artifacts/packages/candidates/1.6.15-media-dependency-updates/`. The two Mac builds were unsigned. [Product builds](https://github.com/instinctual/plank/actions/runs/48611965374)

On an Intel N150, the Ubuntu package's FFmpeg libraries decoded full-range HEVC 10-bit 4:4:4 RGB through VA-API. The decoder, Y410 surface export and GPU sampling checks each passed 180 frames at 60 fps. On Apple Silicon with macOS 27.2.1, the exact candidate libraries passed all four VideoToolbox hardware fixtures, including full-range RGB identity in 8 and 10 bits. On the Rocky workstation, the installed 1.6.15 worker advertised NvFBC, Native X11 and all three NVENC profiles on the existing kernel and NVIDIA driver. A live session on that RPM and installed Mac Client sessions on 26.7 and 27 remain to be checked. [Ubuntu hardware probe build](https://github.com/instinctual/plank/actions/runs/48612049696) · [Mac hardware probe build](https://github.com/instinctual/plank/actions/runs/48612043424)

The shared transport includes Quinn's Unix UDP receive-address fix. Each incoming FEC video stream can queue up to 4 MiB of payload or 4,096 datagrams, whichever limit it reaches first. This caught all packets in 100 isolated 1.6 MB keyframe bursts. Linux and macOS each recovered all 2,700 frames across three 150 Mbps runs with 0–5% induced loss. The worst per-phase p95 was 5.32 ms on Linux and 11.06 ms on the qualification Mac. [Quinn change](https://github.com/quinn-rs/quinn/pull/3043) · [Transport qualification](https://github.com/instinctual/plank/actions/runs/48611564490)

## Linux Host startup recovery

The 1.6.13 Linux Host retries capture and NVENC initialization when the GPU or X display starts late. Discovery and sign-in stay available. While video is unavailable, an authenticated video request receives a temporary 503 explaining that the Host is initializing. The Host advertises each capture source and encoder profile after it passes its probe. [Linux Host startup and session ownership](docs/architecture/host-session-supervisor.md)

During an installed cold-boot test, the service started with GPU access withheld. The same worker advertised video 3.24 seconds after access returned. The operator then confirmed live video through both NvFBC and Native X11. The desktop worker logged NvFBC capture for the first session and a Mutter RGB10 frame for the second. The test override was removed. All 33 workstation CTest checks and the hardware qualification passed on NVIDIA 595.104.02, including 2160p60 HEVC 10-bit 4:4:4 encoding.

The tested RPM was built from parent `43a49a7de0708b3b60c64cd2e9f99962afa84e81` and Linux Host `a08d0a5540d18cf50b154b228eb157fbc404172e`. Its SHA-256 is `adfd97d300fc9eced180b47708933a1b0b3be3c58db8b65220748921291806fc`. The installer and manifest are in `artifacts/packages/candidates/1.6.13-linux-video-startup/`. [Rocky package and regression tests](https://github.com/instinctual/plank/actions/runs/48600773544/job/149346803979)

## Version-matched desktop candidates

The PLANK and PLANK Client `main` branches include the source used for the 1.6.12 candidates.
**1.6.12-client-ui-refresh** is staged in `artifacts/packages/candidates/1.6.12-client-ui-refresh/`.
All four packages were built from parent `46ff9642c06adc4326f40fff9c53d56e1c22ed6b`, Client
`2222d3f0a97460e1b4bec803eb57bbdd6e89c758`, Linux Host `262565f42d31c4f184d321cf74666c3f4f0053a7`
and Kymux `4ee4654d6f15ae30e39056f97b51761fe15322fe`. Host build dependencies remain
`2c41dbaff9745a52b4e3f4533db97124310074a7`. Client common-C and qmdnsengine retain the pins in the 1.6.11 section below.

The Mac top toolbar sits against the upper edge of the fullscreen picture. It uses the AppKit view's safe area and the visible title bar on the session display. Hover either at the top of the display or just inside the picture to reveal it. The native Cocoa window test changes and restores the view's safe area during fullscreen. The Qt tests cover top and side placement with the system bars both hidden and covering the picture. The remaining visual check is to use the controls as the bars slide away in an installed Mac session. Chris owns the 26.7 hardware check. [Session toolbar](docs/user/client-interface.md)

The branch includes `optional-tangent-driver` through merge `13a4ca6b`. The Rocky RPM's external requirements and weak dependencies match the tested 1.6.7 RPM. Tangent forwarding uses a separately provisioned driver matched to the installed kernel. The earlier DNF tests covered a fresh install and an upgrade on the pinned EL9.7 kernel. Live panel qualification on these candidate RPMs remains open. [Optional driver and DNF results](https://github.com/instinctual/plank/blob/a8911afb/HANDOFF.md#rocky-host-candidate-with-optional-tangent-forwarding)

| Installer | SHA-256 | Hosted checks |
| --- | --- | --- |
| Rocky Host | `a41b261aa8761303fe0f17b1a5dd3cec67ea774708c01c796ae6bf54d87c128d` | [Build](https://github.com/instinctual/plank/actions/runs/48573961281) |
| Ubuntu Client | `d207c021e8885ab089535bc722b4b40870d034259bf775440160a068b38ba867` | [Build](https://github.com/instinctual/plank/actions/runs/48573538515) |
| Apple Silicon Host | `c152e09d7ed2ca280646d902161fc955a9d32dc3665434a4f6ec1c31f033bfd2` | [Build](https://github.com/instinctual/plank/actions/runs/48575025950) |
| Apple Silicon Client | `d585293458eec73b4880ff87ab5c7c8575fa782877843e1999b4975c45c5d4bd` | [Build](https://github.com/instinctual/plank/actions/runs/48575018811) |

Both Apple Silicon installers have a 26.7 deployment target. Apple accepted notarization and the runners verified the stapled tickets and Gatekeeper assessments. The temporary signing permission was removed. Local checks confirmed all four downloaded installers' identities, sizes and checksums against their runner manifests.

## Desktop Client interface candidate

**1.6.11-client-ui-refresh** has verified Ubuntu and Apple Silicon Client installers. The operator accepted the toolbar changes. The dotted handle moves a toolbar along its current edge. Releasing it saves both the dock and its relative position so the toolbar stays reachable when a window is resized or a new session opens. A hidden side toolbar can be revealed by a one-second hover on its saved edge or in the central 720 × 16 logical pixels at the top of the session. Both gestures reveal the vertical toolbar at the saved height. It stays visible while the pointer is in the activation area and follows the ordinary five-second hide delay after the pointer leaves. [Desktop Client controls](docs/user/client-interface.md)

The Ubuntu DEB was built from parent `fa8ad95ee5ed747d0d2f1b6361e0cc50a9b03204` and Client `f49558805d785954f8c36745a6fca3ccc34997d6`. Client dependencies are common-C `c7d1b83143be1511735526ae8ce75a6d5c25f63c` and qmdnsengine `920c097ffa742e2968290f15d4dde6693aec02e5`. Its SHA-256 is `13884817f591aae9b61f3adb37058339e03427254cd706fd3c25acf57eb9916d`. The package is in `artifacts/packages/candidates/1.6.11-client-ui-refresh/linux/`. The renders and compositor logs are in `artifacts/qualification/client-ui-refresh-1.6.11/`. [Ubuntu package and tests](https://github.com/instinctual/plank/actions/runs/48562539201) · [Fast Qt preview](https://github.com/instinctual/plank/actions/runs/48562200717)

Hosted GNOME Wayland tests passed at 100% and 125% scaling for both sides in fullscreen and windowed sessions. The tests start hidden, hover at top center, verify the actual position, and exercise a stationary window entry, a remote drag, auto-hide, and a subsequent side reveal. The placement tests drag the real handle to both limits, reload the saved placement at a different window size, and check scrolling in a window shorter than the controls.

The signed Apple Silicon PKG targets macOS 26.7 and newer. Its build used parent `ca728c0c77f28b0e3c2a363846a65206979bba5d` and the same Client commit as Ubuntu. The parent commits differ only in `HANDOFF.md`. Apple accepted notarization, the stapled ticket validated and Gatekeeper accepted the installer. The downloaded PKG’s SHA-256 matches the runner’s `22a37cdbc4b42cdd313e6f18a41bfc40291e9218cc103ef760899abed7c1eb8b`. The installer is in `artifacts/packages/candidates/1.6.11-client-ui-refresh/macos/`. The temporary signing permission for this branch was removed after the build. [Signed Mac package](https://github.com/instinctual/plank/actions/runs/48566668387)

The unsigned Apple Silicon Client passed its SDK 27 build and Qt/Metal checks with deployment target 26.7, including top-edge hover when AppKit owns the pointer. Installed Mac session acceptance on both supported OS versions and a hands-on Ubuntu pointer and pen check in Flame remain open. The previous checkpoint records the bookmark layout, scaling preview, statistics panel, two-decimal side loss display and idle Wacom cursor fix included in this candidate. [macOS checks](https://github.com/instinctual/plank/actions/runs/48562243335) · [1.6.10 checkpoint](https://github.com/instinctual/plank/blob/bfe2dbb3ba43eddfab13f5c8f8068aea96fd39cd/HANDOFF.md#desktop-client-interface-candidate)

The matching 1.6.11 Rocky RPM was built from `13a4ca6b53d83a11061ee77751f9ac3f7675040e` with optional Tangent forwarding. The signed Mac Host PKG was built from `a7580509f4a8bb3de4a4006879529a1bbd48e6a1`. Both are alongside the 1.6.11 Clients. The Mac Host deployment-target fixture now builds the executable declared by its app bundle and checks independent executable and metadata mismatches. [Rocky RPM](https://github.com/instinctual/plank/actions/runs/48572314959) · [Signed Mac Host PKG](https://github.com/instinctual/plank/actions/runs/48572615187)

## Published 1.5.10 release

PLANK 1.5.10 was published on December 8, 2026. All six public downloads
were verified by byte count and SHA-256 against the staged installers,
checksum list and build manifest. The local installers are in
`artifacts/packages/releases/1.5.10/`. [Official GitHub release](https://github.com/instinctual/plank/releases/tag/v1.5.10)

The annotated tag `v1.5.10` points to the Ubuntu DEB source,
`e1578e00aac6127c7b7c1afae6b4e92b805ecb5a`. The Rocky RPM and both Apple
Silicon PKGs use main `0a63460e1e86ab5a53e12c5a14a44a5f5666edc6`.
The difference is the Ubuntu packaging check for the shared bookmark form. All four
share Client `88f2f7ebdd2baf6743988742204a76987ea2ffc7`, Linux Host
`262565f42d31c4f184d321cf74666c3f4f0053a7`, Host build dependencies
`2c41dbaff9745a52b4e3f4533db97124310074a7` and Kymux
`4ee4654d6f15ae30e39056f97b51761fe15322fe`.
[Release notes and Rocky prerequisites](docs/releases/1.5.10.md)

| Installer | Package | SHA-256 |
| --- | --- | --- |
| Rocky Host | plank-host-1.5.10-1.el9.x86_64.rpm | `ae0aae166253c855c777cb4a5411a107a1a205a076ddf0f9b43160e1e96c37fb` |
| Ubuntu Client | plank-client_1.5.10_amd64.deb | `d221217f344c906ffa23878ca2d3b4f5b2244b36a53587e403b37ca0903b4914` |
| macOS Host | plank-host_1.5.10_arm64.pkg | `c2deada0c54c42e246b80c0c05f112f9076c2c9751c86b3e3cce58b957421fb0` |
| macOS Client | plank-client_1.5.10_arm64.pkg | `a6dd58f12cff4c1937572b818944c4f7747fcf0de7b544a758d2b9c6d96dde9c` |

Ubuntu and macOS now save Window Mode per bookmark. New and existing
bookmarks default to Borderless. The session toolbar and command-line
overrides last for the current launch. Hosted tests cover older bookmarks,
two bookmarks on one Host, editing and reopening them, and the selector at
100% and 125% scaling. Both packaged Client executables contain the new
controls. [Client and package checks](https://github.com/instinctual/plank/actions/runs/48172508094)

Rocky DNF displayed the reboot notice exactly once for install, upgrade and
reinstall in an isolated transaction fixture. The finished Host RPM contains
the identical post-transaction script. The macOS Host PKG targets 26.7 and
newer, and the Client PKG targets 15 and newer. Apple notarization, stapling
and Gatekeeper verification passed on both.
[Rocky RPM build](https://github.com/instinctual/plank/actions/runs/48168881608/job/147841306940) · [Signed Mac Host](https://github.com/instinctual/plank/actions/runs/48168893724) · [Signed Mac Client](https://github.com/instinctual/plank/actions/runs/48168900721)

The qualified Mac passed three consecutive 150 Mbps transport matrices
(0–5% induced loss, 2,700 frames). The tested 1.5.10 revision and the
installers have identical native transport and Mac Host inputs. The earlier
installed Linux capture and bitrate results are below. Installed sessions
with the final installers remain a separate acceptance step.
[Transport qualification build](https://github.com/instinctual/plank/actions/runs/48167409753)

## Linux capture and live bitrate candidate

`capture-video-details` package source `4604402434589738672cb7e47a371b9c09c6b5ba`
for 1.5.08 pins Linux Host `262565f42d31c4f184d321cf74666c3f4f0053a7`,
Client `e38604bf48d8e564be70457976f6cf06812cac30`, Host build dependencies
`2c41dbaff9745a52b4e3f4533db97124310074a7` and Kymux
`4ee4654d6f15ae30e39056f97b51761fe15322fe`.

The Rocky Host uses NVENC for all supported encoding profiles. Native X11
selects HEVC 10-bit 4:4:4. NvFBC offers three NVENC profiles. Client H.264
software decoding remains available. Valid toolbar changes update the running
encoder and its VBV between frames. The control thread reports the accepted
target, including the previous target when a driver declines a change.
The Host now publishes one initialized CUDA driver table and destroys encoders
on the thread that owns their CUDA context. An installed 1.5.04 crash during
bitrate-triggered teardown reached a null CUDA event-destruction entry.
[Rate negotiation](protocol/dynamic-bitrate.md) · [Hardware test procedure](docs/hardware/nvidia-595-desktop-capture.md#live-bitrate-qualification)

On NVIDIA 595.104.02, an independent 60 fps encoder test replayed the same
24 real 4K RGB10 DPX frames at each target. HEVC at 5120×2160 delivered
75.30, 24.64 and 75.30 Mbps. H.264 at 3840×2160 delivered 75.16, 24.57 and
75.13 Mbps. Each run returned 720 consecutive pictures and only the startup
IDR. The H.264 probe exceeded its 8 ms p95 encoder timing target in both the
varying-rate and constant-rate runs. Eight workers completed 512 CUDA context
cycles and destroyed 1,536 real GPU events. The driver-retry and bitrate
fixtures passed normal and sanitizer runs. [Hosted component tests](https://github.com/instinctual/plank/actions/runs/48159622352)

The verified Rocky RPM (SHA-256
`67f39a85effa7b907cc0a4866eb70e2a8aba6977634fdc8a774fec2a443233ec`)
upgraded the test Host from 1.5.04. The installed executable matched the
package; DNF changed only PLANK. Configuration, certificate and the running
VFX application survived the upgrade. The session reconnected on verified
Mutter RGB10. A 1.5.04 Ubuntu Client tested 6 changes on Mutter and 9 on
NvFBC with the same HEVC 10-bit 4:4:4 profile. Targets ranged from 10 to
150 Mbps. The operator confirmed smooth playback on both. The encoder stayed
open through all 15 changes. In one-second Client samples within 1.8 seconds
of the adjustments, decoding averaged 60.01 fps on Mutter (18 samples) and
60.02 fps on NvFBC (22 samples), with zero network or overflow frame drops.
[Rocky package build](https://github.com/instinctual/plank/actions/runs/48159549469/job/147808542493)

The Ubuntu DEB SHA-256 is
`9fcc05e61b8f0eed25bd6d49b4d97c62021cc09cb469cb057cb342a23f9e0191`.
Both Linux installers are in
`artifacts/packages/candidates/1.5.08-capture-video-details/linux/`.
Both macOS products passed unsigned build and component checks. [Combined build](https://github.com/instinctual/plank/actions/runs/48159549469)

The same branch carries the NvFBC sign-in to verified Mutter RGB10 handoff,
XShm fallback, the **Video** toolbar details and per-bookmark selection of
Element panels on Ubuntu. Bookmarks start with no panels selected. Wacom input
is automatic. GDM login/logout and physical controls for selected/unselected
panels remain installed acceptance items. [Earlier installed Client work](https://github.com/instinctual/plank/blob/4473db90/HANDOFF.md)

The previous checkpoint records the earlier zero-loss loopback timeout and its
passing rerun with the original thresholds. [Transport gate history](https://github.com/instinctual/plank/blob/4473db90/HANDOFF.md#capture-video-details-and-bookmark-usb-forwarding-candidate)

## Rocky Host 1.5.03 ELRepo driver candidate

Candidate source `df100da5da1018dcbe1defd3aca01325a1e50247` on
`tangent-elrepo-driver` requires ELRepo's `kmod-usbip`. The Host and Client
application pins and the transport lock match 1.5.02. All four hosted product
jobs passed. The Rocky RPM SHA-256 is
`554d65fd58e9bee4e937ebcb49a5b167c6c943a99795a5aa7dca505c78df3960`.
[Hosted build](https://github.com/instinctual/plank/actions/runs/48114278709) · [Rocky installation](README.md#install-and-connect)

DNF upgraded the installed 1.5.01 Host and installed ELRepo's EL9.9 driver.
The running Host advertised Tangent support after its service restart. The
kernel, NVIDIA driver, Host configuration and TLS certificate were preserved.
Isolated upgrades also verified that replacing a 1.5.02 bundle preserves an
already installed vendor module. An end-to-end panel control test on the
installed candidate remains open. [Qualification](docs/development/plans/tangent-panel-forwarding.plan#rocky-host-kernel-updates)

## Rocky Host and transport updates in 1.5.02

Mainline package source `5122ac49cb7077549276bd0bed5b6707a01a4232` includes
the signed EL9.7 and EL9.9 Tangent USB/IP drivers and their corresponding
sources. The EL9.9 driver matched all 84 required kernel symbols on
`5.14.0-741.27.1.el9_9.x86_64` in the isolated qualification.
[Driver PR](https://github.com/instinctual/plank/pull/38) · [Kernel qualification](docs/development/plans/tangent-panel-forwarding.plan#rocky-host-kernel-updates)

The shared transport now uses `bytes 1.12.2`, `libc 0.2.191` and
`anyhow 1.0.105`. The application and Kymux gitlinks match the 1.5.01
build. All four product jobs passed on the combined PR and again on main.
The Linux installers are in `artifacts/packages/releases/1.5.02/linux/`.
Both downloads matched the workflow manifests. The finished RPM also passed
the kernel selection, upgrade and removal checks after download.
[Transport changes](https://github.com/instinctual/plank/compare/a02fa4d9...ff998fe3) · [Mainline build](https://github.com/instinctual/plank/actions/runs/48047583648)

| Installer | SHA-256 |
| --- | --- |
| Rocky Host RPM | `7fc614ccb8e7c0a580c836ab47eee202b42d0b9bc491d5447c2d9e5985d70bbe` |
| Ubuntu Client DEB | `4f47643702139e1a7e045d949ea048dc694cf0fdb05276665db60a876a3dccd1` |

## 1.5.01 mainline

Linux Native X11 compositor capture and the NVENC defaults are on `main`.
The Linux Host pin is `38987bb05b8866ead6b578c0663632bdc5a2682d`. Its only
change since the verified candidate is the Host README. The Client pin is
`e25949c8cf4c5bee3f1e4c6eb1b0d1bf11ac9bee` and the Kymux pin is
`4ee4654d6f15ae30e39056f97b51761fe15322fe`.

On a depth-30 GNOME/Xorg desktop, enabling the packaged GNOME Shell
extension lets HEVC NVENC use complete 10-bit compositor frames. Native
X11 uses XShm for software H.264 and when compositor capture is unavailable.
The existing Native X11 bookmark on a 1.4.27 Ubuntu Client exercised the new
Host path. The 1.5.00 Client changed the source label to **Native X11 — 10-bit
source** and kept the saved selection. The 1.5.01 Client change is the
in-app changelog and package version. [Capture setup](docs/hardware/nvidia-595-desktop-capture.md#compare-the-two-sources-in-a-flame-session)

The Linux Host defaults to `nvenc_twopass = auto` and `nvenc_vbv_increase = 250`.
Both capture sources use single-pass HEVC and quarter-resolution two-pass
H.264 under `auto`. A VBV increase of 250 gives NVENC a 3.5-frame bitrate
budget. Explicit configuration values take precedence. Both codecs initialized
at 250 on the installed 1.5.00 Host using its administrator configuration.
The 623-frame real-footage comparison measured other VBV settings, including
0 and 400. [Encoder measurements](docs/hardware/nvidia-595-desktop-capture.md#linux-host-nvenc-settings)

The installed compositor tests recovered all 1,024 channel codes across
the sampled ramp frames. The original stepped tear was absent on the
operator's playback test. The two matched +400 Native runs averaged 59.99 and
59.98 decoded fps, with fresh compositor frames averaging 16.67–16.68 ms apart.
[Installed color results](docs/hardware/nvidia-595-desktop-capture.md#installed-performance-and-color) · [Whole-system timings](docs/hardware/nvidia-595-desktop-capture.md#whole-system-playback-and-compositor-frame-rate)

**Verified branch packages.** Candidate source
`2a2148b7932da95eeb2d35d177c366a3df20c869` used Linux Host
`c921a9b1d8aec013596189e23c6f142de7d64163` and the Client and Kymux pins
above. All four platform build jobs passed. Both Linux installers are in
`artifacts/packages/candidates/1.5.01-native10-compositor-capture/linux/`.

| Installer | SHA-256 |
| --- | --- |
| Rocky Host RPM | `19c44f74e9451560583341001afc901b260310ee9b0ca4f6a290a44a19b1422f` |
| Ubuntu Client DEB | `fff5fa50f2c62f65738bca7c0f243bcb346b7c646df19ec08cfb3726a1cd887a` |

The RPM contained the expected configuration and retained RPM's protection
for customized files. [Candidate build](https://github.com/instinctual/plank/actions/runs/48033147042) · [Earlier candidate and probe records](https://github.com/instinctual/plank/blob/6c398577f3020257daa023bbe2dea92c6f39186e/HANDOFF.md#native10-host-candidate-1428)

## Published 1.4.27 release

The [official GitHub release](https://github.com/instinctual/plank/releases/tag/v1.4.27)
was published on December 7, 2026. The annotated tag points to package source
`92adcc545135ce2fa73c21253cf1cc3353ed83d8`. It pins Client
`578af40440e5107baf50dd8351444c8340f02e1e`, Linux Host
`8b02eac3119245374cb2c7cb01471b0ac1d2adf6` and Kymux
`4ee4654d6f15ae30e39056f97b51761fe15322fe`. The four installers match the
original workflow manifests and the local catalog at `artifacts/packages/releases/1.4.27/`.
All six published assets, including the manifest and checksums, were verified
by size and SHA-256. See the [release notes](docs/releases/1.4.27.md).

| Installer | Bytes | SHA-256 |
| --- | ---: | --- |
| Rocky 9.7 Host RPM | 6,755,284 | `88136ff67b98e93e1ccb6c4c8e54b13f3458e9e731fbf61c910ae262d0a031fb` |
| Ubuntu 26.04 Client DEB | 14,691,380 | `2bc4ee71777c44c7ada97005652fe9eabb7af76b0d1028c25f4845dc5b145e36` |
| macOS 26.7+ Host PKG, Apple Silicon | 6,592,564 | `cbfcc009c5ed64fe4dea934d5cbf15df1a70fdcd5049fddf1be768ede5d4b6b9` |
| macOS 15+ Client PKG, Apple Silicon | 70,622,603 | `27759a1ee79b6868a1d2f2a0702f9db1c5a249ab6dd3d27f1e6c6f00ce666797` |

The automatic mainline build produced both Linux packages. The macOS Host
display-recovery test reached its 200 ms deadline before its first display
creation attempt. It passed all 37 checks on a retry at the same commit.
Both Linux jobs and the Mac Client passed on the first attempt.
[Mainline CI](https://github.com/instinctual/plank/actions/runs/47172666953).

Apple notarized both Developer ID–signed Mac installers. Their stapled
tickets validated and both passed Gatekeeper. The local qualification
record at `artifacts/qualification/mainline-1.4.27/provenance.json` includes
the build jobs, toolchains, recursive dependency pins and package checks.
[Host signing](https://github.com/instinctual/plank/actions/runs/47180724345) ·
[Client signing](https://github.com/instinctual/plank/actions/runs/47180745004).

The operator confirmed that candidate `1.4.27-client-viewport-rounding`
fixed the black picture when resizing a live macOS session. Its parent was
`8f8b1d5a4819d1390254f3c653cebb759d115efd`. Mainline uses the same Client
revision and the existing mainline transport. Both Clients passed the exact
2557 × 1430 window regression, adjacent heights and split-display coverage.
The native Cocoa/Metal test presented a fresh frame after each resize.
At publication, installed streaming checks for 1.4.27 were still open,
including the macOS 15 Client check.
[Candidate tests](https://github.com/instinctual/plank/actions/runs/47159214932) ·
[Signed candidate](https://github.com/instinctual/plank/actions/runs/47163002151).

## Earlier 1.4.22 build checkpoint

The 1.4.22 package build used `4449300ed0d7fe383f0c25d03a925f83b3ccb8b2`.
Both Linux installers have verified hashes in `artifacts/packages/releases/1.4.22/linux/`.
The Linux package and unsigned Mac regression builds passed. The exact Mac
transport executable recovered all 2,700 frames across three 150 Mbps loopback
matrices on the authorized development Mac.
Apple's developer agreement blocked notarization for the original 1.4.22
Host and Client runs `44829276164` and `44829281215`. CI commit `89a14a79`
added error categories to identify that condition in protected signing jobs.

`main` includes Tangent Element forwarding from Ubuntu Clients to Rocky Hosts
and the shared 4 MiB QUIC receive-buffer request. The parent pins the same
Client, Linux Host and Kymux revisions as their respective `main` branches.
The 1.4.21 candidate implements Element Tk, Mf, Kb and Bt forwarding and
retains the KnobX1. All four physical panels have the same measured 27-byte HID
report and endpoint layout. Their captured descriptors passed the production
manifest round trip.
The Mf-only profile selected for an older peer accepted only the Mf. USB I/O
errors, temporary claim failures, idle cancellations and local queue pressure are
handled per panel. See the [protocol](protocol/tangent-panels.md) and
[hardware plan](docs/development/plans/tangent-panel-forwarding.plan).

The 1.4.21 package source is `0846e788e23a631fceef564789af5e71699ab55c`,
with Client `f0cac4126cfb6eb7d2217a9747f290e11b9dcabd`, Linux Host
`8b02eac3119245374cb2c7cb01471b0ac1d2adf6` and Kymux
`4ee4654d6f15ae30e39056f97b51761fe15322fe`. Exact recursive pins are
recorded with the Linux installer hashes in
`artifacts/qualification/tangent-panel-forwarding/element-1.4.21/qualification.json`.

[Hosted build 44794024295](https://github.com/instinctual/plank/actions/runs/44794024295)
passed both Linux package jobs and both unsigned Mac regression builds. The
encrypted test exchanged four panel manifests, retired one slot and continued
with another. Rocky passed three 150 Mbps transport matrices. Ubuntu passed
30 panel tests and 17 DEB packaging fixtures. Both Linux installers were
downloaded to `artifacts/packages/candidates/1.4.21-tangent-panel-forwarding/linux/`.
Their hashes matched the original workflow manifests. Independent payload checks
verified the DEB's active-seat USB rule and both maintainer hooks, and the RPM's
original signed driver, corresponding source and license.

Mainline `6056c09f` passed the Linux Host and Client builds and both unsigned
Mac builds. The first Linux Host attempt recovered the complete video frame
and counted 65 missing source symbols before FEC where the test requires zero.
A single retry on the same commit passed that check and all three 150 Mbps
loss matrices. Both attempts reported the same 2 MiB socket buffer. A local
diagnostic also reproduced the assertion with a smaller buffer. The cause on
the hosted runner remains open. [Mainline CI results](https://github.com/instinctual/plank/actions/runs/44812075584).

The authorized Rocky Host and Ubuntu Client are running the verified 1.4.21
packages. The running Host supervisor, media worker, PAM broker and Client
executable matched their packaged hashes. The Host answered HTTPS serverinfo
with the Tangent capability and loaded its packaged VHCI driver. The relaunched
Client's active desktop user could open the connected KnobX1 USB node read/write.
The Host configuration, identity and TLS files and the Client configuration and
preferences retained their original hashes. Both machines retained their boot IDs.

On 1.4.20, TangentHub opened the forwarded KnobX1 and the genuine Mf enumerated.
Emulator controls previously passed through the compatibility probe. Live controls,
display feedback, simultaneous use, hotplug and takeover on 1.4.21 still need
operator testing. Machine inventory and raw captures stay private.

The previous candidate build and installation are recorded at
[`dd5db332`](https://github.com/instinctual/plank/blob/dd5db332/HANDOFF.md).
That candidate's shared receive-buffer change passed the Linux hosted and Mac
hardware 150 Mbps qualification. The flow-control changes here are confined to
USB submissions on the optional peripheral lane.

## Receive-buffer investigation context

The preceding 1.4.19 candidate (`59e0d3d1`) passed Ubuntu packaging and both
unsigned Mac builds, but two Host runs failed a strict loss matrix in the zero-loss
phase, with one missing frame and zero proxy kernel drops. Its native video/FEC
path was unchanged from main and the test did not activate Tangent forwarding.
One targeted retry instead reported missing source symbols before FEC despite
exact reconstructed video. Similar assertions had failed during the earlier
1.4.18 builds, as recorded below; this was not a wholly new observation.

A read-only local observer reproduced receive-socket overflow on both that
candidate and a clean main checkout. The main socket first dropped packets
75 ms into its test. Hosted main comparison `44478883295` passed all matrices.
Socket defaults/grants differed across hosted runs, so successful previous builds
do not establish identical receiving capacity. The local evidence supports explicit
receive headroom, but does not establish the exact cause of every hosted failure.
The operator authorized the bounded correction; no threshold was relaxed or
automatic retry loop introduced. Earlier failed runs and detailed evidence remain
in the preceding checkpoint and private audit, rather than being erased by passes.

## Earlier 1.4.18 release

**PLANK 1.4.18 is published** at
[GitHub Releases](https://github.com/instinctual/plank/releases/tag/v1.4.18).
The operator authorized commit, push and release. `macos-display-sleep` is merged
into main; it is the baseline for the active Tangent development branches.
All four packages were freshly built from main and published. The Client update
is bundled release notes only; Linux Host and transport runtime sources are
unchanged. No additional deployment is queued.

The annotated release tag points to package source
`cd8b6936f9215b69e18918a3161ba4300c0284ff`.
Tag object: `7829ba31cc7019b4136f5202e41db661eaa2edf0`.
Later commits update documentation; never move the tag or relabel installers.
Release ID: `442328108`.

| Source | Release revision |
| --- | --- |
| Linux Host | `c71333d72cf43843a79a77df82f521547682d6c5` |
| Client | `121ed3eb6daffb116f33194074109e2bdad9a38c` |
| Kymux | `9e1a7e304abe4ad6b42a7a10ef41eae2b16fb31f` |
| Client common-C | `c7d1b83143be1511735526ae8ce75a6d5c25f63c` |

The Client changes after accepted runtime `821e77da` are release notes only.
Native Apple/AVP remains separate; retain its branches as described below.

## Display wake correction and installed candidate

Authenticated preparation now wakes the console before creating or changing
displays, waits for active/non-sleeping output, and bounds retries of the same
virtual-display identity. A failed first setup can still wake the desktop and
allow topology/preparation to retry. Preparation and active streams hold scoped
idle-display-sleep protection, released on all exit paths before capture drain.
Power preferences, screen-lock security, identity and protocol are unchanged.
See [the focused plan](docs/development/plans/macos-display-sleep.md).

The exact **1.4.18-macos-display-sleep** candidate remains installed on the
authorized affected Mac; publication did not replace it with the mainline PKG.
Candidate source: `fb5cff4b63004c387313dbbf68cbaf3420737d64`.
Package:
`artifacts/packages/candidates/1.4.18-macos-display-sleep/macos/plank-host_1.4.18-macos-display-sleep_arm64.pkg`.
Package SHA256:
`ae8912f49f009bae948d7b6eb7c4aed96b6da62bf0f9fe5bd9efc9bbec3eca4a`.
Installed executable SHA256:
`1fc88609f2b3ce5cad69670bde0584fba74801e27bb0731c411bab59166ac02e`.

The operator authorized installation and PLANK restart. Both services restarted,
HTTPS serverinfo returned 200, and logs showed successful resolution preparation.
Configuration and machine-key hashes, console user, WindowServer and boot time
were preserved. No logout, reboot or global power setting change occurred.
A later read-only observation found the 5120×2160 session still running with the
PLANK idle-display assertion held for 10m58s and no logged display failure or
stream stop. This does not prove a deliberately idle or asleep-reconnect test.

Interactive sleep/reconnect/idle-timer acceptance and assertion release after
an installed disconnect remain unrecorded. Do not induce logout/reboot or explicit
sleep without authorization. A pre-fix five-second OS wake cleared the stale
registration without restarting the old worker. Raw evidence and access are
private; use the private notes README. Remote install staging is removed.

## Published packages and validation

All four installers are in `artifacts/packages/releases/1.4.18/` and attached
to the release with the source manifest and checksums. All six asset sizes and
SHA-256 digests were verified before and after publication. Public checksums and
manifest use basenames; the local catalog retains platform-relative paths.
Both Mac packages are signed, notarized, stapled and Gatekeeper-accepted.

| Product | Successful workflow | Artifact attempt |
| --- | --- | --- |
| Linux Host | `43121785326` | `linux-host-43121785326-2` |
| Ubuntu Client | `43121785326` | `linux-client-43121785326-1` |
| macOS Host | `43121831964` | `signed-macos-host-43121831964-2` |
| macOS Client | `43121836018` | `signed-macos-client-43121836018-1` |

The 1.4.18 Hosts targeted Rocky Linux 9.7 and macOS 26.7 or newer. The Clients
targeted Ubuntu 26.04 and macOS 15 or newer. Both Mac packages used Apple
Silicon and SDK 27. Installed macOS 26.7 validation was still open for this correction.

Native Mac tests passed 37 display recovery scenarios, nine readiness cases
(378 checks) and 26 real-QUIC/synthetic capture session scenarios (941 checks).
The 138-test CI source policy, privacy, clipboard, package and Client
compositor/input/launcher gates passed. Linux transport passed three 900-frame
150 Mbps loss matrices with zero unrecovered frames and zero proxy kernel drops.

Initial Linux Host and signed Mac Host jobs failed the unchanged native round-trip
test at `native.rs:583`: payload recovery was exact, but a zero-missing-source-symbol
assertion observed 45 and seven symbols before FEC. One targeted retry per failed
job passed with identical source, assertions and limits; successful sibling jobs
were retained. The independent unsigned Mac Host also passed. The cause remains
unestablished. No test was weakened or automatic retry loop added. Preserve this
as an unresolved test-reliability observation, not a proven runner defect.

Transport sources are unchanged from 1.4.12, whose retained development Mac
qualification passed three identical-load matrices with no unrecovered frames.
Its exact executable SHA256 is
`999dd66f6d26a8aaf00019fa4c50aadf573472ec47f8fd4aaedc2bfafbb5942b`.
No new Mac transport performance soak or mainline package installation occurred.
Evidence is in `artifacts/qualification/mainline-1.4.18/` and the candidate's
qualification directory; raw CI/deployment logs remain private. Download staging
is removed. [Release notes](docs/releases/1.4.18.md) record the fix and limits.

## Earlier startup fixes and deployment boundaries

The shared Application Support permission correction and optional-metrics startup
correction remain in main; see releases [1.4.16](docs/releases/1.4.16.md) and
[1.4.15](docs/releases/1.4.15.md). They retain protected PLANK paths and default-off
Mac metrics. Do not deploy Mac Host 1.4.11–1.4.14, whose fixed-count configuration
startup regression is superseded. Deployment details and earlier candidate
hashes are preserved in private inventory and the preceding checkpoint.

The authorized development Mac's last observed installation remains the earlier
1.4.15 startup candidate; this release did not access or upgrade it. Metrics use
UDP export to Telegraf; a closed TCP port does not diagnose the UDP collector.

## Build workflow to preserve

Use the [release runbook](docs/development/build/release-build-runbook.md) and
[hosted-build guide](docs/development/build/github-builds.md).
All four products reuse verified dependency caches. Linux Host and Ubuntu Client
also reuse validated compiler outputs; Mac application/transport objects compile
fresh. Clean source/build directories, fresh linking, tests, package verification,
signing and full CUDA architecture coverage remain mandatory.

For 1.4.18, compiler hits were Host **337 C/C++, 151 Rust, six CUDA** and
Client **250 C/C++, 66 Rust**. Earlier matched Host cache qualification reduced
worker time from **15m58s to 6m43s**, with identical Host binary digests.
These are observations, not promised build durations. The four Host C/C++ cache
error counters include expected negative preprocessing checks; cache I/O errors
and timeouts were zero in the qualification.

Inspect existing workflow runs at the exact source SHA before dispatching more.
For this release, the automatic main push supplied both Linux packages; only
signed Mac builds needed separate dispatch. Do not duplicate an applicable
running/successful Linux job merely to call it a release build. Documentation-only
checkpoints do not require rebuilding the already verified source.
Use clean-bootstrap only for explicit bootstrap/dependency qualification.

For a future authorized Native10 component experiment, use
`linux-native10-tests` before a full Host package build. It qualifies the actual
production headers and exports GPU probes without rebuilding the media stack.
It does not replace full package or installed-stream acceptance.
Details and measurements are in
[the build iteration plan](docs/development/plans/host-build-iteration.plan).

## Native10 state

The XShm backend retains bounded buffer reuse. Its 1.4.13 hardware test
streamed 68,450 frames at 5120×2160 and validated buffer reuse across
reconnection. The earlier XShm tearing investigation found mixed frames before
encoding, including 5 of 450 captures with a source fence. That investigation
ended with the original display configuration restored. [XShm buffer qualification](docs/development/plans/native10-buffer-reuse.plan) · [R595 tests and current compositor results](docs/hardware/nvidia-595-desktop-capture.md)

## Metrics and provisioning

Metrics/Wacom observation work is merged. The shared optional exporter sends
bounded Influx line-protocol datagrams over IPv4 loopback to Telegraf, normally
UDP 28991. PLANK contains no database token, remote collector listener, new
transport lane or Telegraf service installation. Disabled metrics create no
activity observer. Schema/configuration: [metrics guide](docs/user/metrics.md);
implementation and evidence: [metrics plan](docs/development/plans/metrics-telegraf.plan).

The operator selected InfluxDB 2, existing InfluxQL Grafana queries and local
Telegraf on Linux Hosts/Clients. Linux collection and real Client/Host metrics
were verified. Macs have no separately installed Telegraf agent for this work.
Addresses, bucket/data-source identities, credentials and the private provisioner's
current state remain outside this public repository.

Ubuntu Wacom activity covers active PLANK sessions only, to either Host OS.
It records movement/tip-down counts and observation availability, not coordinates,
strokes, pressure values or tool identities. Physical workstation-only use is
excluded. Dashboard Wacom reporting uses one-second buckets with no activity hold;
missing observations remain distinct from measured idle. The exporter's separate
recent-activity state retains its one-minute definition. These are interaction
observations, not conclusions about productivity or attendance.

The final dashboard has eleven panels and 25 visual queries, separate Hosts and
Clients selectors, no bookmark grouping, `fill(none)`, and Table legends using
Last non-null values. Encoder Target is Host-only. Generic activity, queue,
observation/event and statistics-age panels were removed. Real pen records and
queries were verified; no synthetic activity was written to the live database.

The private appliance repository owns its provisioning/credential policy.
Public builds never depend on it. Fresh-appliance provisioning acceptance remains
separate; consult that repository's current handoff rather than old deployment
instructions here. No fleet rollout is queued.

## Shared baseline and retained work

Accepted hardening is on main; see
[the completed checklist](docs/development/plans/code-review-hardening.md).
Shared video FEC is source-first, with a 4 MiB outgoing queue, 2 MiB minimum
in-flight window and 1 Gbps controller budget. There is no application datagram
pacer or unbounded queue. Reliable-data pressure pauses/resumes reads; explicit
takeover and security failures remain terminal. Local C ABI is 14 and ALPN is
`plank-native/2`; rebuild static consumers against matching headers.

The former separate Apple-native checkout at parent `f96a1b81` and Client
`7580c06f` is the historical baseline for the unified PLANK Vision source above.

Retain `codex/macos26-host-test` and `macos-host-test`: both serve approved
contributor testing/signing workflows even though their source changes are in
main. Their signing/approval policies were rechecked on November 14. Main
protection was discussed, not enabled.

The operator authorized retiring **21 merged branches and three PLANK2 branches**
on November 14. Cleanup removed 23 remote and 17 local branch refs across the
parent, Kymux, common-C, build-deps and libvirtualhid repositories; one Kymux
branch existed only locally. PLANK2 is retired; its separate repository was not
modified. Native Apple/AVP, contributor-test, production/default and open
dependency-PR branches were preserved. Retained Native Apple dependency pins
remain reachable through production branches. Working trees, production gitlinks
and the release tag were unchanged.

Eight obsolete `macos-signing` deployment-branch permissions were removed.
Only `main`, `codex/macos26-host-test` and `macos-host-test` remain allowed;
the contributor approval registry is unchanged. Exact deleted refs and policy
IDs are recorded in the private audit directory. This was branch/policy and
documentation housekeeping; no package rebuild or deployment was needed.

## Next work and qualification limits

The installed 1.4.21 pair is ready for the next operator test in Flare. Exercise
controls and display feedback on each genuine Element model, unplug one while
using another, and check panel ownership through disconnect and takeover.
The remaining check for the display-wake fix is a deliberate sleep/reconnect
and idle-timer session test when the operator chooses to run it. Preserve Terminal and active sessions on the
authorized development Mac; never reboot automatically.

Package/loopback results are not blanket installed hardware acceptance. Retain
the platform-specific gates in [acceptance criteria](docs/development/acceptance-criteria.md):
capture/encode and exact-format 10-bit decoding/presentation, 4K/5K and multi-display
modes, Wacom/Tablet Margins and recovery, A/V listening/synchronization, microphone,
camera, clipboard, Mac permissions/uninstall and login/locked takeover.
The Apple Silicon Host and Client each require macOS 26.7 or newer. For each
product, test the same signed installer on both 26.7 and 27. Chris handles the
installed-session checks on 26.7.

Intel NUC Gen11 is unqualified and its GPU-hang investigation remains stopped;
do not restore it to acceptance or add a runtime generation blacklist.
The earlier surface-timeout investigation is also paused. Wallpaper/Screen Saver
pointer lag, Linux physical-display provenance, application hotkeys and
immediate-paste stress remain separate deferred work. Earlier detailed release
and failed-test records remain in Git history and their qualification directories;
they are evidence, not instructions to publish superseded packages.
