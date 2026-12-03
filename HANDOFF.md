# PLANK handoff

Read `AGENTS.md` and the relevant build runbook first. This is the current
checkpoint; private deployment data stays outside Git. Earlier detailed results
are preserved in [the preceding checkpoint](https://github.com/instinctual/plank/blob/af3b5e2d/HANDOFF.md),
the focused plans and the artifact catalog.

## Client window resize candidate

Both `1.4.27-client-viewport-rounding` installers use parent
`8f8b1d5a4819d1390254f3c653cebb759d115efd` and Client
`578af40440e5107baf50dd8351444c8340f02e1e`. The Linux Host and Kymux pins
match the 1.4.26 candidate below. The Client now maps the edges of the visible
video to source coordinates before computing the crop. At 2557 × 1430,
the previous calculation requested slightly more than the available 1440
source rows and the renderer rejected the frame.

The Qt presentation tests passed on Ubuntu and macOS for the reported size,
adjacent heights, fractional widths and an asymmetric split across two displays.
The native Cocoa/Metal test confirmed a new frame was drawn and presented
after each resize. The signed Apple Silicon installer targets macOS 15.0 and
later, passed Gatekeeper, and carries a validated notarization ticket.
[Hosted tests](https://github.com/instinctual/plank/actions/runs/47159214932) ·
[Signed Mac Client](https://github.com/instinctual/plank/actions/runs/47163002151).

The packages are in `artifacts/packages/candidates/1.4.27-client-viewport-rounding/`.
The Mac PKG SHA-256 is `63ef4459b3713d30bc16d2ebb58baedd98663057821eb88166b042511c99879a`.
The Ubuntu DEB SHA-256 is `faade46675a80a6f57eb541bef276a18613063a092dcc515f919308fa2b00ee5`.
Installed acceptance remains open. With a 2560 × 1440 stream, resize the
window through the previously failing height and confirm the video keeps updating.

## Quinn UDP receive candidate

The Linux packages and the transport tests for `1.4.26-quinn-udp-receive-fix`
were built from `cb1cfd6ea2dbca73bbc201db2640b9f1f021a0e2`. The protected
macOS packaging runs used `14a93d69455f8e48cbd5233ce781b8eb6a006178`.
Only `HANDOFF.md` changed between those commits. Both pin Client
`33e322dabca4ad6d37775ff7f8c54be303234c18`, Linux Host
`8b02eac3119245374cb2c7cb01471b0ac1d2adf6` and Kymux
`4ee4654d6f15ae30e39056f97b51761fe15322fe`. The shared transport uses Quinn
0.11.12, PLANK's quinn-proto 0.11.19 and quinn-udp 0.5.16 with the Unix
receive-address backport. Quinn 0.11.12 requires the 0.5 series. The published
quinn-udp 0.6.3 also predates the fix and still contains the affected receive
code. [Quinn 0.11.12 dependencies](https://crates.io/api/v1/crates/quinn/0.11.12/dependencies) · [Quinn #3043](https://github.com/quinn-rs/quinn/pull/3043).

Both hosted operating systems passed the UDP checks, including source ports
from two senders over IPv4 and IPv6. macOS exercised both single and batched
receive. The Ubuntu runner, Rocky Host package build and authorized Apple
Silicon Mac each delivered 2,700 frames in order, byte for byte, across three
consecutive 150 Mbps matrices at 0%, 0.5%, 1%, 3% and 5% injected loss.
All three reported zero unrecovered source symbols. Worst per-phase p95
delivery was 5.46 ms on Ubuntu, 5.11 ms on Rocky and 11.32 ms on macOS.
Both Linux jobs recorded zero extra proxy drops. macOS does not
expose that counter. The Mac test executable had SHA-256
`49b3423fd8ae7d6003d2e206706e968e551a281fbdbecf6ef6bfeb43d83a12f4`.
[Transport qualification](https://github.com/instinctual/plank/actions/runs/46705708540).

The Rocky Host, Ubuntu Client and macOS Host and Client builds passed with
the vendored UDP crate. All four installers are in the `linux/` and `macos/`
directories under `artifacts/packages/candidates/1.4.26-quinn-udp-receive-fix/`.
Their checksums match the original workflow manifests. [Product builds](https://github.com/instinctual/plank/actions/runs/46705649361).

Apple accepted both Developer ID–signed Mac installers for notarization.
Both tickets were stapled and validated, and both packages passed Gatekeeper.
The downloaded installers specify Apple Silicon and minimum macOS versions
of 26.7 for the Host and 15.0 for the Client. Installed streaming acceptance
is still open. [Host signing](https://github.com/instinctual/plank/actions/runs/46932155471) · [Client signing](https://github.com/instinctual/plank/actions/runs/46932172045).

| Candidate installer | SHA-256 |
| --- | --- |
| Rocky Host RPM | `da4f42171141c1b3706146fb59f62cb9aaf8b810ec0801cb31a7a0880962a193` |
| Ubuntu Client DEB | `8c3533551190b06f158ceafeb4a6e2ac9ac9d68a1724ae720bfb326e04f03d00` |
| macOS Host PKG | `e92bb6e8febb0023dbc0e80b6bb13a8b89c89a1d851e1d20749fbd1b06153d4c` |
| macOS Client PKG | `72f2d7be44f754841496be85fbd83a66cbf97d0dfa390f60bbaa86f2742bbe14` |

A supplemental Rocky builder VM missed a frame at 5% loss with the backport
and at 3% on unmodified main. Its kernel recorded 257 and 24 additional proxy
drops respectively, with an effective receive buffer of 425,984 bytes. These
results remain recorded separately from the controlled Linux qualification.

## Mainline and release checkpoint

Release 1.4.22 is staged at `4449300ed0d7fe383f0c25d03a925f83b3ccb8b2`.
Both Linux installers have verified hashes in `artifacts/packages/releases/1.4.22/linux/`.
The Linux package and unsigned Mac regression builds passed. The exact Mac
transport executable recovered all 2,700 frames across three 150 Mbps loopback
matrices on the authorized development Mac.
Apple reports that a developer agreement requires the Account Holder's attention
before notarization can proceed. Once resolved, resume the original protected
Host and Client runs `44829276164` and `44829281215` for these packages.
The release tag must identify the staged source. CI-only commit `89a14a79`
adds fixed error categories for protected notarization diagnostics.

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

## Published baseline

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

**The tearing investigation is paused by the operator.** Mixed frames were
observed before encoding; extra copying, fences, refresh alignment and temporary
NVIDIA composition settings did not reliably fix it. The final source-fence
control still mixed 5/450 frames. The `native10-coherence` diagnostic branch was
deleted without merging experimental capture code. Original display settings
were restored; observers, loss injection and remote probe staging were removed.
Do not resume without operator direction and a concrete new lead. Unchanged-
screen filtering was explicitly excluded; GPU-resident capture remains deferred.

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
