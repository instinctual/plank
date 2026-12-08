# PLANK handoff

Read `AGENTS.md` and the relevant build runbook first. This is the current
checkpoint; private deployment data stays outside Git. Earlier detailed results
are preserved in [the preceding checkpoint](https://github.com/instinctual/plank/blob/af3b5e2d/HANDOFF.md),
the focused plans and the artifact catalog.

## Linux NVENC default for 1.5.01

Candidate source `2a2148b7932da95eeb2d35d177c366a3df20c869` pins Linux Host
`c921a9b1d8aec013596189e23c6f142de7d64163`, Client
`e25949c8cf4c5bee3f1e4c6eb1b0d1bf11ac9bee` and Kymux
`4ee4654d6f15ae30e39056f97b51761fe15322fe`.
The verified Rocky RPM SHA-256 is `19c44f74e9451560583341001afc901b260310ee9b0ca4f6a290a44a19b1422f`.
The Ubuntu DEB SHA-256 is `fff5fa50f2c62f65738bca7c0f243bcb346b7c646df19ec08cfb3726a1cd887a`.
Both installers are in `artifacts/packages/candidates/1.5.01-native10-compositor-capture/linux/`.
All four hosted platform jobs passed. The RPM contains the expected `250`
and `auto` settings and preserves customized configurations on upgrade.
[Candidate build](https://github.com/instinctual/plank/actions/runs/48033147042)

The Linux Host's packaged and compiled `nvenc_vbv_increase` default is 250.
H.264 and HEVC both use the resulting 3.5-frame bitrate budget for Native
X11 and NvFBC. An explicit setting, including `0`, takes precedence. The
installed 1.5.00 Host also accepted 250 through the administrator's config
and initialized both hardware codecs at that value.

## Native10 candidate 1.5.00

Candidate source `d239da0513cdd6a58027bf0a2fc78f3c9ee31260` pins Linux
Host `f556e1d253d2a14d5315b7d73ff3b06324922337`, Client
`b92d75c12d46b227f8c12aac20de3e9e9d7a0633` and Kymux
`4ee4654d6f15ae30e39056f97b51761fe15322fe`. All four hosted jobs
passed. The verified RPM and DEB are under
`artifacts/packages/candidates/1.5.00-native10-compositor-capture/linux/`.
The RPM SHA-256 is `bc65b1efb69d20bc122bf0fc5f47f01edb2a9d409f78657ad40d8ce90bcb4cd2`.
The DEB SHA-256 is `61d192075e83b1f98c5e25a26e985502c3e7e4bbf5d3f746388d3f34740d9e57`.
[Hosted build and package checks](https://github.com/instinctual/plank/actions/runs/48022623396)

In `[nvenc-encoder]`, `nvenc_twopass = auto`
selects single-pass HEVC and quarter-resolution H.264 for both NvFBC and
Native X11. An existing explicit value applies to both codecs. The Clients
label the saved Native source **Native X11 — 10-bit source**. Its wire ID
and bookmark value are unchanged.

The installed Rocky candidate's startup probes logged single-pass HEVC
and quarter-resolution H.264. The qualification GPU encoded the complete
623-frame DPX sequence for the settings review. [NVENC settings results](docs/hardware/nvidia-595-desktop-capture.md#linux-host-nvenc-settings)

At 5K60, a live Flare loop delivered 59.98–60.00 decoded fps through Native,
NvFBC and Native again with the packaged VBV setting. At VBV +400, one
Native session fell to 39.84 decoded fps. Median fresh capture took 50.00 ms
and encoding took 4.24 ms. Repeating the same three source selections at
+400 yielded 59.99, 60.01 and 59.98 decoded fps. Two 75-second traces
confirmed fresh Native captures every 16.67–16.68 ms. The intermittent
capture delay remains the qualification gate. [Whole-system and compositor timings](docs/hardware/nvidia-595-desktop-capture.md#whole-system-playback-and-compositor-frame-rate)

## Native10 Host candidate 1.4.28

The Rocky Host candidate is **1.4.28-native10-compositor-capture**, built from
parent `db4ea55114f6d1410fcc6fa71bf7426a8754f145` and Linux Host
`bb7f274e761bd42b226fed95d6f298ee22e37f8e`. The verified RPM is under
`artifacts/packages/candidates/1.4.28-native10-compositor-capture/linux/`.
Its SHA-256 is `30bd9dd691bf6438d3630139544e2ac5a34fbfedc7817668b18b0528426f74e2`.
[Rocky package](https://github.com/instinctual/plank/actions/runs/47915972950) ·
[Native10 component and sanitizer checks](https://github.com/instinctual/plank/actions/runs/47915853616).

The candidate uses the existing Native X11 bookmark and HEVC NVENC profile.
The opt-in extension selects compositor capture for the attached GNOME/Xorg
user. The packaged extension enabled and disabled in a private GNOME 40 Xorg
desktop. A transaction dry run passed on the Rocky qualification Host. In
isolated NVIDIA 595.104.02 hardware checks, the packaged producer and the
candidate RPM's Ada NVENC conversion kernel processed 480 synthetic frames
across two successive connections at each of 3840×2160 and 5120×2160.
Verified samples from both resolutions decoded as full-range identity
`gbrp10le`. The candidate has also streamed a 5120×2160 Flare loop to an
Ubuntu Client. Compared with XShm, average GPU utilization fell from 72% to
35% and median Host capture-to-packet time rose from 14.80 to 16.68 ms.
Received gray and RGB stripe ramps yielded all 1,024 codes per channel across
the sampled frames. The operator replayed the original clip that exposed
the stepped tear and found the moving edge clean with compositor capture.
On that clip, single-pass NVENC reduced median encode time from 4.99 to
4.11 ms at a 75 Mbps target. The operator saw no quality difference in
the live comparison. In a separate test with three real-footage excerpts,
single-pass used 59.5 Mbps against 63.1 Mbps for two-pass and scored within
0.07 dB on pooled RGB PSNR at the same 75 Mbps target. At matched payload
rates within 1% per excerpt, single-pass scored slightly higher on all three.
On a full 623-frame 10-bit re-export, single-pass used 8.3% less payload
at the same target with comparable image quality. Median encode time fell
from 4.99 to 4.16 ms. The 95th percentile varied with GPU load.
The 1.4.28 test used quarter-resolution two-pass before the 1.5.00 upgrade.
[Installed results](docs/hardware/nvidia-595-desktop-capture.md#installed-performance-and-color)

## Native10 compositor prototype

Branch `native10-compositor-capture` starts at `41ae1702` after publication of
1.4.27. The release and its product pins remain the baseline. The experiment
builds standalone probes. Hosted run `47903076462` at `a160c60c` supplied
the binaries for 14,400 checked 4K/5K synthetic frames. Run `47906923254` at
`d85e448e` supplied the probes for the 9,600-picture matched HEVC comparison.
At 5K, GPU capture-to-NVENC submission p95 was 1.33–1.43 ms, compared with
7.81–7.99 ms for the shared-memory control. The operator requested completion
of isolated tests and deferred live Flame testing. The [final component run](https://github.com/instinctual/plank/actions/runs/47908774258)
passed at `779a0499`. Its exact artifact encoded and verified a further
120 frames at each resolution on the qualification GPU. Use the [results and test
boundaries](docs/hardware/nvidia-595-desktop-capture.md#isolated-compositor-experiment-december-7-2026)
and [probe instructions](probes/linux/mutter-native10/README.md) before further work.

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
Installation and streaming qualification of the new mainline packages,
including the macOS 15 Client check, remain open.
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

Host targets remain Rocky 9.7/macOS 26.7+; Clients remain Ubuntu 26.04/macOS 15+.
Apple packages are Apple Silicon. SDK 27 gates remain; Chris owns macOS 26.7
installed validation. New 26.7 acceptance was not recorded for this correction.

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

Bounded buffer reuse and timing are accepted and merged. The last verified
hardware-test Host installation was **1.4.13-native10-buffer-reuse**, from root
`b57e0796` / Host `35a44af8`; private inventory holds deployment details.
The operator reported normal playback after a Native10/HEVC NVENC 5120×2160
session of 68,450 frames over approximately 19 minutes, averaging 16.6674 ms
between encoded packets. It used two initial pool allocations with no retirements
or allocation failures. Reconnect left only the two current SHM segments.
Configuration was preserved and the desktop application stayed open.

This supports reducing allocation/registration stalls, not a matched FPS, CPU
or whole-stream latency gain. XShm readback still dominates. Installed x264
acceptance was not repeated; buffer/color fixtures passed. See
[the buffer plan](docs/development/plans/native10-buffer-reuse.plan) and
`artifacts/qualification/native10-buffer-reuse-1.4.13/`.

**The earlier consumer-side tearing investigation was retired.** Mixed frames were
observed before encoding; extra copying, fences, refresh alignment and temporary
NVIDIA composition settings did not reliably fix it. The final source-fence
control still mixed 5/450 frames. The `native10-coherence` diagnostic branch was
deleted without merging experimental capture code. Original display settings
were restored; observers, loss injection and remote probe staging were removed.
Unchanged-screen filtering was explicitly excluded. The current branch tests a
producer-side handoff in isolation. Live desktop testing is deferred.

The [R595 desktop capture review](docs/hardware/nvidia-595-desktop-capture.md)
records the read-only 595.104.02 driver and KMS checks, the shipped Rocky
screencast formats and the requirements for a compositor-provided frame.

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

Native Apple/AVP work remains on parent `avp-dual-display` at `f96a1b81` and
Client `7580c06f`, in `build/worktrees/native-builds`. Earlier
`apple-native-integration` and `native-builds` checkpoints are contained there.
Vision TestFlight 0.1.0 (13.1) was delivered; headset acceptance remains pending.
Read that branch's HANDOFF and retain its protocol pin when resuming. Rebasing to
C ABI 14 requires removing the obsolete `config.session_mode` assignment and
`SETUP_READY` allowance. Do not merge or delete this work as desktop cleanup.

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
Chris owns the identical Host package's macOS 26.7 session validation; Client
compatibility remains macOS 15 and 27.

Intel NUC Gen11 is unqualified and its GPU-hang investigation remains stopped;
do not restore it to acceptance or add a runtime generation blacklist.
The earlier surface-timeout investigation is also paused. Wallpaper/Screen Saver
pointer lag, Linux physical-display provenance, application hotkeys and
immediate-paste stress remain separate deferred work. Earlier detailed release
and failed-test records remain in Git history and their qualification directories;
they are evidence, not instructions to publish superseded packages.
