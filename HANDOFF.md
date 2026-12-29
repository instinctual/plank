# PLANK handoff

**[PLANK 1.8.5](https://github.com/instinctual/plank/releases/tag/v1.8.5)**
is the latest published release. The [shared development version](packaging/VERSION) is **1.9.2**.
All six installers use the same tagged source. See the
[release checks and download hashes](#current-desktop-packages) and the
[remaining hardware tests](#hardware-checks-still-open). The Rocky RPM
now supplies a [factory configuration](#185-rocky-host-factory-configuration).

Start [local checks](docs/development/build/release-build-runbook.md#local-checks)
on demand. Trusted builds use the [Linux Builder](docs/development/build/local-linux.md)
and [dedicated Mac](docs/development/build/local-apple.md). GitHub hosts the
source, PRs and downloads. Review outside contributions before deciding
whether to request a [manual hosted check](docs/development/build/github-builds.md).
Keep outside code away from the internal builders. No push, PR, timer or
scheduled workflow starts a build or dependency scan.

## 1.9.2 desktop connectivity indicators

Ubuntu and macOS use independent instances of the same monitor and dialog.
The public Client defaults to Internet checks on and VPN checks off. The
administrator supplies VPN-only targets in the [Client policy](docs/user/client-internet-connectivity.md).
Keep deployment names and addresses outside this repository. One Internet
reply is enough for OK. VPN checks all targets concurrently and requires
every reply for OK. Partial coverage shows an amber dot and the reply
count, for example 4/5. The live VPN dialog and launcher use the same
completed round. An all-name failure shows DNS failed. Keep the configured
names across rounds without saving resolved addresses. Only the visible
launcher runs checks. Status never gates a login or changes bookmark availability.

The earlier 1.9.1 installers accepted one successful VPN reply. Existing
policy values carry over on upgrade. Customized files may retain the old
comment about a single reply.

### Staged desktop Clients, December 28

Both full 1.9.2 builds came from pushed `main` commit
`4db6c6226d97c17307f7fa8fdef43ab7c377f068`. The 12 recursive Git revisions
match the [shared catalog](#shared-build-catalog). The release folder holds
only the two requested Clients. No installation, publication or TestFlight
upload took place.

- Ubuntu 26.04 amd64, 677 seconds, 14,448,240 bytes.
  `artifacts/packages/releases/1.9.2/linux/plank-client_1.9.2_amd64.deb`
  SHA-256 `4eae05e92aab66dfc8655244f0b0ecaf7330b6d5228b99d87564e50d69b7c0cf`.
- macOS 26.7+ arm64, 421 seconds, 71,192,004 bytes.
  `artifacts/packages/releases/1.9.2/macos/plank-client_1.9.2_arm64.pkg`
  SHA-256 `f3bd29afbdf15aa8be34e5091d1166b06e72cbfc60098cda641ca19caba3465a`.

Verified source, platform, versions, file sizes, checksums and sidecars.
Both Qt 6.10.2 builds passed 64 connectivity tests, the titleless display
wait dialog checks on first open and reopen, and the offline platform icon
test. Local policy checks passed 265 CI, 25 catalog and 21 privacy tests.

Ubuntu passed the full package, sanitizer, PipeWire, Wacom, scaling and
dual-display Wayland suites. Compiler cache totals were 393 hits, 45 misses
and zero errors. In isolation the unpacked DEB reported partial for four
of five replies, OK for all five, no response for zero, and DNS failed for
an unresolved list. The Internet indicator remained independent. The test
GL driver cannot exercise live GPU handoff. The Mac build used Xcode 27.3
and SDK 27.3. Verified Developer ID signing, accepted notarization,
stapling and Gatekeeper. Installed sessions and physical device checks
remain open on Ubuntu, macOS 26.7 and macOS 27.

### Candidate catalog

Both build modes use `artifacts/packages/candidates/<version>-<branch>/`.
Check `validation.level` for each installer in a candidate `manifest.json`.
The earlier 1.9.2 Ubuntu branch candidate is `quick`. The staged Ubuntu
installer above passed the full checks.
See the [quick build procedure](docs/development/build/release-build-runbook.md#quick-ubuntu-test-candidate).

### Connectivity candidates, December 28

Both 1.9.2 desktop Clients use Qt 6.10.2 and commit
`7580accbd56df355beab09dec70e715d8fdd60dc` on `desktop-ins-ui`. The 12 external
revisions match the [shared catalog](#shared-build-catalog). Verified the
package manifests, check levels and SHA-256 digests.

- Ubuntu 26.04 quick DEB, 178 seconds, 14,447,796 bytes.
  `artifacts/packages/candidates/1.9.2-desktop-ins-ui/linux/plank-client_1.9.2-desktop-ins-ui_amd64.deb`
  SHA-256 `a39b66118c7208aa894be957be412d7d0b6eac582655ae01e3ecf6b5c96c929a`.
- macOS 26.7+ arm64 PKG, 416 seconds, 71,191,767 bytes.
  `artifacts/packages/candidates/1.9.2-desktop-ins-ui/macos/plank-client_1.9.2-desktop-ins-ui_arm64.pkg`
  SHA-256 `5a464dd4d0628994bb1f0fd5e7897161e7f17a324b4cfff976b30dac73152c55`.

Both platforms passed 64 connectivity tests. An isolated test of the
unpacked Ubuntu Clients gave four of five targets a working path. Version
1.9.1 reported success and 1.9.2 reported partial coverage. The Qt launcher
fixture showed 4/5, identified the missed reply and returned to OK on
recovery. The Internet indicator remained independent. Ubuntu recorded
258 compiler cache hits, 20 misses and zero errors. The Mac build used
Xcode 27.3 and SDK 27.3. After the local watcher exited with 143, the
same Mac job completed through `--collect` without a rebuild. Signing,
notarization, stapling and Gatekeeper passed. Full Ubuntu verification and
installed sessions on Ubuntu and macOS 26.7 and 27 remain open. No rollout
or release.

<details>
<summary>Earlier 1.9.1 connectivity candidates</summary>

Built both Qt 6.10.2 desktop Clients locally from
`5509533403fa6a67bee80d459f358f23e9272d2d` on `desktop-ins-ui`. The 12 external revisions
match the [shared catalog](#shared-build-catalog). The package manifests,
versions and SHA-256 checks passed.

- Ubuntu 26.04 quick DEB, 219 seconds, 14,442,044 bytes.
  `artifacts/packages/candidates/1.9.1-desktop-ins-ui/linux/plank-client_1.9.1-desktop-ins-ui_amd64.deb`
  SHA-256 `9e62c5e679790e0ce713c0b5b868008608c9c7faab7b2c48f5816b3a333f347f`.
- macOS 26.7+ arm64 PKG, 410 seconds, 71,191,767 bytes.
  `artifacts/packages/candidates/1.9.1-desktop-ins-ui/macos/plank-client_1.9.1-desktop-ins-ui_arm64.pkg`
  SHA-256 `711da72f5e38cfecdcf256f0033d3562f2a256d8c4364d1459561d27a95f5860`.

Both platforms passed the 51 connectivity tests. They cover DNS changes,
timeouts, cancellation, the two independent dialogs, compact layout, and
hidden-window behavior. Ubuntu reused Rust, Cargo and FFmpeg with 228 cache
hits, 50 misses and zero cache errors. An isolated run of the unpacked
Client checked the configured targets and opened and closed the live
dialog. The Mac build used Xcode 27.3 and SDK 27.3. Native configuration
tests passed, along with signing, notarization, stapling and Gatekeeper.

The quick DEB is for testing only. Extended session, sanitizer and scaling
checks still require the full Ubuntu build. Verify installed sessions,
including macOS 26.7 and 27, before release. No deployment or release was
performed.

</details>

## 1.9.0 desktop Client interface

The Ubuntu and macOS desktop Clients share the INS UI Workspace palette,
controls and workstation dialogs in Qt Quick. The application and the
session fixtures select the same Material style. Mac installer permissions
keep their native controls. The QML and SVG resources ship in the Client.
There is no external theme checkout, service or new build dependency.
See [Using the desktop Client](docs/user/client-interface.md).

The launcher uses existing Host capabilities and the saved capture source
to choose Apple or Linux artwork. Wake PC remains administrator-controlled
and limited to saved offline workstations. Take Over stays selected on a
session conflict. Cancel starts selected for a new Host identity, removal
and quit. Keep the CLI takeover state without a bookmark header.

The shared version also applies to future Host, native Apple and relay
builds. The desktop interface work does not change their behavior. Keep
the [existing external revisions](#shared-build-catalog) for this work.

### Desktop candidate checks, December 28

Both Clients were built locally from `8506391946a7387a721b8e8766b3573345c76426`
on `desktop-ins-ui` using Qt 6.10.2. The 12 recursive dependencies match
the [shared catalog](#shared-build-catalog). Both entries and
`SHA256SUMS` were checked under `artifacts/packages/candidates/1.9.0-desktop-ins-ui/`.

| File | Seconds | Bytes | SHA-256 |
| --- | ---: | ---: | --- |
| `linux/plank-client_1.9.0-desktop-ins-ui_amd64.deb` | 742 | 14,432,716 | `f241076d5066a11cb54d8c0f21bebebeefc6829cbfd66708f7989657dd532edc` |
| `macos/plank-client_1.9.0-desktop-ins-ui_arm64.pkg` | 410 | 71,179,356 | `cbce99518ef173b3d8a7e03407aa1ccbee64fc0753f7a79ebb109a3b78700ab2` |

The full Ubuntu 26.04 run reused the verified FFmpeg, Rust and Cargo
inputs. Compiler cache totals were 404 hits, 34 misses and zero errors.
Ubuntu passed the launcher, bookmark editor, PipeWire, Wacom, sanitizer,
package upgrade, Wayland, scaling, dual-display and synthetic 10-bit
checks. The signed arm64 Client passed
the Mac session, fullscreen, Metal and permission fixtures on Xcode 27.3
with SDK 27.3. Developer ID, notarization, stapling, Gatekeeper and the
26.7 minimum were verified. Local checks passed 264 CI, 19 package
collection and 21 privacy tests, plus repository layout and documentation.
The Mac session tests now run with the production Material style. The
separate native installer permission fixture also passed.

The 1.9.0 pair superseded the 1.8.7 Mac installer and is retained for
comparison. In the earlier Ubuntu run a 4,096-frame PipeWire test
stalled in the third instrumented cycle. No audio code or threshold was
changed. Both 1.9.0 test variants passed at 1,024 and 4,096 frames.

Installed acceptance remains open for Ubuntu, macOS 26.7 and macOS 27.
Exercise live sign-in, cancel and confirm takeover, wake policy, side
toolbar and session recovery alongside the usual audio, video and input
checks. These are uninstalled desktop Client candidates.

## 1.8.6 on-demand builds

Use `python3 scripts/build/local-checks.py plan` to preview affected jobs,
`policy` for source and privacy checks, `changed` for the selected builds
and `full` for the full local suite. The
[dependency report](docs/development/dependency-maintenance.md) is a separate,
explicit request. GitHub security alerts remain enabled. Automated security
PRs and the old weekly version schedule are off. The first scan of the
new inventory compared 58 release pins and made 152 advisory queries.
It listed 36 potential updates and 18 advisory IDs across five dependencies
without lookup errors. Review the affected versions and local patches
before drawing conclusions. No pins changed.

### December 28 verification

These are measurements from separate development snapshots. No release,
workstation installation or TestFlight submission was made. The
[12 external revisions](#shared-build-catalog) are unchanged.

- The desktop Clients compile the version in a separate object. The new
  qmake fixture checks the reported label and the unchanged compiler inputs.
  On the Mac, Make 3.81 failed the original subsecond test. The fixture
  now separates label changes by a clock tick on that platform.
- Three Ubuntu quick candidates took 332, 281 and **153 seconds**. The
  last run overlapped independent bookmark, media and compilation tests.
  The full Ubuntu verification took 599 seconds at
  `c1bc2e825974cc15d438184bbfae2be5e52099fc`.
  Both warm quick runs reused the same verified Rust, Cargo and FFmpeg
  inputs and had 265 compiler hits, 13 misses and zero errors. The full
  verification had 410 hits and 28 misses. Quick builds retain the ordinary
  package identity. Use them for testing only. Run the full candidate or
  release path before distribution.
- At `db9dbc0cb1f9c562ffa7b042b664a4d21ee4acde` the on-demand
  policy command passed the privacy and layout checks plus 264 CI,
  19 package collection and 21 privacy tests. The local Qt development
  builds took 119 seconds on Ubuntu and 124 seconds on macOS. Repeating
  the unchanged Ubuntu build took 2 seconds. These runs made no installer.
- The separate Linux clipboard tests passed five negative controls.
  The transport suite covered the local UDP grants, both telemetry
  variants, eight Telegraf records, C ABI and three 150 Mbps matrices.
  All 2,700 frames recovered through 5% controlled loss. Worst phase p95
  was 19.715 ms. Vulkan passed 53 checks and its negative control.
- Unsigned Mac Host checks passed in 256 seconds at
  `30239474bdcdfac154c4e65e355de1acb4a7405c`.
  The Mac Client and native verification runs used
  `c13fbd1f281be7941897f75aeb141a31d891fd80`. The desktop Client
  took 180 seconds. Vision, iPad, the Mac pilot and Setup took 173, 199,
  146 and 132 seconds respectively. The Mac used Xcode 27.3, SDK 27.3
  and desktop deployment target 26.7. The Linux desktop used Ubuntu 26.04
  with Qt 6.10.2 and GCC 15.2.0.
- The native inspection run used
  `87d5182fc581ee218b912649b9186f97925aa607`. Fetching its unsigned
  pilot ZIP again from another checkout reproduced the original bytes
  and provenance. The 1.1 qualification number has no TestFlight meaning.

Find the three Ubuntu test packages under `artifacts/packages/candidates/1.8.6-*/linux/`,
the numbered pilot under `artifacts/packages/candidates/1.8.6-native-archive-check/`
and the four unsigned verification results under
`artifacts/qualification/local-apple/verify-*/`. The shortened commit names in
the table identify the measurements above.

| Output | Bytes | SHA-256 |
| --- | ---: | --- |
| Ubuntu 7b74b0ddb | 14,429,380 | `a73ef6e4aef48e2be24fab838d29d7c04fe241beb58ad24100f3efdade6ea64c` |
| Ubuntu c1bc2e825 | 14,427,852 | `dba4096a34e87acb783c17a83f7205efe1e93c137068b9ac86851c7366d76964` |
| Ubuntu 405fb482d | 14,426,868 | `fe6f136a2247655a7eb31a3fdc436f9c77783f87b8eb6663d1bdf74870cc16d9` |
| Numbered pilot ZIP | 8,148,113 | `345378faaeea60f09682ca31488ca90a97277cd5ed2a8b267007cfba3001b8c3` |
| iPad | 9,100,390 | `acfbcea531ab1e55826855623389ae472990c6c58071b82ebba32ffbfed14b8b` |
| Native Mac pilot | 8,148,111 | `587562e570c1d4513838850ee943860aa45fd0d7ceda22d6892758e014c42c41` |
| Relay Setup | 9,559,206 | `6ab8f9ec7a0bfc4663de3cbc49b8266a0f0353cb4b1c12f679037fb7f7374de7` |
| Vision | 12,517,788 | `c98c959e991b9478ddd9fbf0e66d8f119d1a1d95ac6e4b5bde27de98ab83318b` |

## 1.8.5 Rocky Host factory configuration

The [Host RPM](packaging/README.md#host-rpm) ships a separate, ordinary
`/usr/share/plank/host.conf.default`. Only `/etc/plank/host.conf` is active.
Restore defaults explicitly after a successful package transaction and
before applying local overrides. Never delete the active file before DNF.

The dedicated Linux Builder produced
`artifacts/packages/candidates/1.8.5-host-config-defaults/linux/plank-host-1.8.5-0.host_config_defaults.1.el9.x86_64.rpm`
from `bb5a9df59793e326e351d2a96318a719e6b96881` in 320 seconds with the
same [12 external revisions](#shared-build-catalog). SHA-256
`493ac5b6a2364c7d62cad3df87ecf7e4b39669bacd9d1d21c863fe7dc7dce432`.
The package checks verified identical, independent files and the RPM flags.
All three 900-frame transport tests passed with no unrecovered frames.

Isolated DNF upgrades to the release RPM from 1.8.2, 1.8.4 and the
1.8.5 candidate preserved custom settings and supplied the factory file.
Repeating `dnf install` left missing and edited files unchanged.
`dnf reinstall` restored a missing or edited template and preserved
customized active settings. An upgrade or reinstall also restored a
missing active file. These tests covered the configuration files only.
Package scripts, services and workstation installation remain unverified.

## Full package check on December 24

Nine outputs used the pushed main snapshot
`7394a2e136d46b8a3481157097dc8c0e79211a68`. The Mac Host failed twice
while comparing two topology snapshots during asynchronous display
restoration. The test-only correction at
`112b5ea78a14597061b50774d7c150ecf448adb6` waits for the existing
release signal within three seconds, then verifies both dimensions
and two matching authenticated snapshots. Both original attempts
stopped before signing. The corrected test passed
with normal and deliberately delayed disconnects. It retains the original
authentication and replay assertions. The separate abandonment check passed
normally but showed sensitivity to a delay applied to every restoration.
Its 60.3-second sleep is unchanged.

The Linux Builder and dedicated Mac ran desktop and Linux relay jobs.
The [native workflow](https://github.com/instinctual/plank/actions/runs/51630543358)
produced Vision, iPad and native Mac build 147.1. The
[Setup workflow](https://github.com/instinctual/plank/actions/runs/51630550082)
produced build 102.1. Both TestFlight steps were skipped. The desktop PKGs
passed notarization, stapling and Gatekeeper. No release, production
installation or hardware acceptance followed for 1.8.4. The coordinated
[1.8.5 release](#current-desktop-packages) supersedes the mixed set.

Wall time was 38m 25s. Local jobs include transfer and tests. The
hosted times exclude scheduling. The table shows successful attempts.
Find the staged main packages under
`artifacts/packages/releases/1.8.4/`, the Host candidate under
`artifacts/packages/candidates/1.8.4-macos-display-lease-test/`, and
the device archives, checksums and timing report under
`artifacts/qualification/1.8.4/7394a2e13/`. The [external Git
revisions](#shared-build-catalog) are unchanged.

| Output | Seconds | SHA-256 |
| --- | ---: | --- |
| Mac Client PKG | 420.8 | `80324950c3c300d042ede33a63c7c22b02cc39c4e048108c58037e0c93b1911e` |
| Mac Host candidate PKG | 328.5 | `986cefba572a237173d48ceb8ebb688a433f1d8459490052826bb940d9574955` |
| Native Mac pilot ZIP | 369 | `164a5a18e4ba9a9cd01b2b9b8cc740c62df54d9a256b66547cfd704b881d44a7` |
| Relay Setup archive | 144 | `869467239afcc288c205a4968180615652873c7ed9d395c4f5aa44c550ab7d39` |
| Relay amd64 DEB | 242.4 | `c4b7448eeb7fb88ce3fcfe5930256c359611c7eb2a1a58d1afa472b4bedf1dc2` |
| Relay arm64 DEB | 1135.1 | `70f8d36b367c4adb03d498f3553b41ab7e393cf19b5e84c81dfa54527b942c0c` |
| Rocky 9 Host RPM | 321.2 | `ac4cd3e8f01b56544e0e42e7394ebe4779cf98a7149fdb90db53d7e3c3b3f9c6` |
| Ubuntu Client DEB | 605.7 | `ac90ceeb6c3b4e46144fc2956c656c177f1bc0bb83eaf433f2c1c9204b867ed1` |
| Vision archive | 252 | `95c5943ff72f7a959d19fb58cecb295a9ebddbbd983737084ba042af19f8f8fc` |
| iPad pilot archive | 223 | `13bca076192b0f950cae80cbac2030260c50f9c4d5e635374b60f27b653abcda` |

Compiler cache hits were 552/607 on Rocky and 333/429 on Ubuntu.
All seven prepared Linux desktop dependency groups were reused. Three
Rocky C++ preprocessing errors coincided with optional Boost probes.
There were no cache read errors, write errors or timeouts. All 15 hosted
Apple dependency lookups hit. See `build-times.txt`, `timings.csv` and
`package-checksums.txt` in the qualification directory for details.

## Next build system work

The following paths still require explicit manual dispatch. Retain them
until the replacement has passed equivalent checks.

1. Run the three privileged Mac Host fixtures in a disposable macOS guest.
   Keep signing isolated and never grant the build account unattended root
   permission. Until then, record the full unsigned hosted Host run at the
   release SHA. Keep Mac transport timing qualification on the authorized
   development Mac with the exact hosted test binary.
2. For TestFlight, keep the protected hosted jobs. A local replacement
   needs a separate authorized delivery identity, durable per-app build
   numbers, interrupted-upload reconciliation and an approved verification
   with Apple. Local inspection archives cannot be promoted into submissions.
3. Compare native Debian ARM64 relay builds against emulation if hardware
   becomes available. Review dependency findings only on operator request.

## Local Apple development builder

On December 24 the dedicated Apple builder signed, notarized and stapled
both **1.8.4-local-apple-builder** installers unattended. The signed source
was `1347496f5709585139eda5b7b211bf42ff6117c1`. The [12 external Git
revisions](#shared-build-catalog) are unchanged. Both arm64 PKGs target
macOS 26.7 and newer. Apple accepted both and Gatekeeper approved them.
The Linux Builder validated both packages and re-collected them by job ID
without signing again. Find them under
`artifacts/packages/candidates/1.8.4-local-apple-builder/macos/`.

| Package | SHA-256 after stapling |
| --- | --- |
| Host | `44056ec8e43a088c72188377e17ef22d554b295764e45e0816d0cc2e72f0ad1c` |
| Qt Client | `0138b7e7b61943247407fe93eb5f1c728d252402ebc6c5aa09af0d617ad044f8` |

The [standalone fullscreen diagnostic](probes/macos/fullscreen-window.md)
also passed unattended notarization and collection at
`91d3e3342ddee70c03edc4aeb6e4c24b75781801`. Its DMG is separate from the
installers under `artifacts/packages/diagnostics/1.8.4-local-apple-builder/macos/`
with SHA-256 `1bf43ba990f0e996a7539aeb801fe8728b3840e151365029f3849c84591d306f`.

The initial manual qualification at `fd2820a54` passed all three root-only
fixtures. Root-owned test bytecode blocked cleanup of that trial. The
unattended path uses no sudo. The full unsigned Host job runs the installer
filesystem and both cross-user handoff tests. Require it on the same SHA
and target before release. Rebuild release PKGs from pushed `main`. Both
versions of macOS still need live acceptance. No release or TestFlight
upload was requested for this builder change.

For [development](docs/development/build/local-apple.md), use
`scripts/build/local-apple.sh client` or the corresponding product.
At `bfdb038e0`, a clean Client development build took 120 seconds and
a one-file edit took 53 seconds including transfer. Both ran 14 Qt suites.
The latter compiled one C++ file and reused all Rust crates. Use the
separate `--sign` path when an installer is needed.

At `618477df8` the Mac Host, Qt desktop Client,
PLANK Vision, iPad pilot, native Mac pilot and AVP Relay Setup passed
development builds on Apple Silicon with Xcode 27.3. Inspected Mach-O
deployment targets were 26.7 for all three Mac apps, 26.0 for Vision and
iPad, and 27.0 for Setup. The development worker uses the explicit `dev-local`
identity and never issues a package, invokes notarytool or sends a build
to TestFlight. Keep signing credentials outside build checkouts.

The initial clean bootstrap at `6def5d08e` also passed desktop transport,
the complete uninstalled Qt Client checks, the native Apple shared suite,
native bridge video loopback and Vision, iPad and Setup archive verification.
SDK and tool versions are recorded in the private builder manifest. The
privileged Host installer and cross-user handoff tests remain hosted.
No hardware or installed-session acceptance is implied.

## Build status and next work

See the [staged desktop Clients](#staged-desktop-clients-december-28) and the
[1.8.6 build system checks](#186-on-demand-builds) for local results.

| Channel | Last verified state |
| --- | --- |
| Linux desktop | [1.9.2 staged Client](#staged-desktop-clients-december-28) · [1.8.5 Host](#current-desktop-packages), installed tests pending |
| Mac desktop | [1.9.2 staged Client](#staged-desktop-clients-december-28) · [1.8.5 Host](#current-desktop-packages), signed and notarized, installed tests pending |
| Published release | [1.8.5](https://github.com/instinctual/plank/releases/tag/v1.8.5) · [six installers and three records verified](#current-desktop-packages) |
| Desktop checks | [Ubuntu playback on 1.8.2](#182-performance-statistics) · 1.8.5 playback pending |
| Native Apple | [1.8.5 archives](#current-desktop-packages) · Vision and pilots 148.1, Setup 103.1, no TestFlight upload |
| Linux relay | [1.8.5 packages](#current-desktop-packages) · both architectures passed container lifecycle tests, [1.7.13 last installed](#live-usb-tests) |
| Internal TestFlight | [Vision 1.7.14 (139.1)](#internal-testflight-1714) · [Relay Setup 1.7.10 (89.1)](#internal-testflight-1710) |
| External TestFlight | [1.7.5](#external-testflight-175) · last verified December 13, no new external submission |
| Local development | Relay Dev 1.7.13 (26) and Vision Dev 1.7.14 (24) |

The [plain-text history](CHANGELOG.txt) is now a separate release download.
It includes the PLANK release tags, the first internal release and the three
standalone relay releases. The records for
[1.0.121](https://github.com/instinctual/plank/blob/424204b40/HANDOFF.md)
and [1.5.10](https://github.com/instinctual/plank/blob/feaebce5c/HANDOFF.md)
confirm those releases despite their missing GitHub release pages.
Use the [release recording steps](docs/development/build/release-build-runbook.md#release-recording)
for each publication.

### Linux Builder migration

The production history at `6cbc0f7f2` contains the Mac login-display fix
and the Linux UDP policy. The shared authoring checkout and catalog moved
to NFS. Rootless Podman uses local XFS for compilation, prepared dependencies,
compiler caches and scratch checkouts. See the private path manifest for
machine-specific locations. The 12 external revisions still match the
[shared catalog](#shared-build-catalog). The six dependency proposals
remain independent. TestFlight delivery stays hosted.

On December 23 the local runner passed 222 CI tests and the layout check.
The [development commands](docs/development/build/local-linux.md#edit-and-test)
took 5 seconds for an isolated Qt bookmark text change and 21 seconds for
a Host C++ change. Both were reverted. Initial development builds took
137 and 227 seconds respectively. After a change to the build tools, focused
checks with warm compiler caches took 40 and 85 seconds. The full Client and
Host package runs took 961 and 439 seconds with other builds in progress.
These timings include tests and vary with contention. The Rocky compiler
cache reported three nonfatal C/C++ errors on the full run and two during
the later focused run. Ubuntu reported zero.

The new Host passed the unchanged loopback test after raising the Builder
UDP ceilings. All three 900-frame loss matrices recovered every frame.
The Ubuntu candidate passed Wayland, scale, PipeWire, sanitizer, launcher
and package checks. Its installed file list and FFmpeg decoder and hardware
configuration inventories matched the hosted candidate. The local DEB lacks
the optional LZMA dependency. The AMD64 and emulated ARM64 relay packages
passed clean install, upgrade and removal checks. ARM64 used the corrected
Podman upgrade fixture from `40634fffc` against the original verified DEB.

The packages below are build-system candidates from successive commits,
stored under `artifacts/packages/candidates/1.8.4-local-linux-builder/linux/`.
Use fresh builds from one main commit for distribution. No release, live
deployment, hardware acceptance or TestFlight upload accompanied this work.

| Linux package | Source commit | Bytes | SHA-256 |
| --- | --- | ---: | --- |
| avp-relay amd64 | `40634fffcecab435546fc21bea36e580dc8dc007` | 606946 | `46b6adf2d27e16ab111130e06b84045d921de85cb96369cff57e7756964ab1ff` |
| avp-relay arm64 | `1d7572b43e2e5ba5f9462dcfc4fc56f018d7a4ca` | 524256 | `d96293ed392bd0333b125044a2ed0bfd002dd94115b83a7a7cbaafe1b73f1e15` |
| client amd64 | `3d2b66da6cc9624e400a6ece3602e32798550cac` | 14427104 | `7779ccb14a8be08c021a134e27b0ba50531ff4c3dd68c77728ac18fceaff0ed7` |
| host x86_64 | `40634fffcecab435546fc21bea36e580dc8dc007` | 5480179 | `8b066495b8e907b811464366cea0a9bec03bbe1d0631038ae41758d7e556189e` |

### 1.8.4 Linux UDP send buffers

The `linux-udp-send-buffer` branch builds on `9219525be` from
`macos-login-display`. Both installers use `0f3460a66789b21c91af4dc7e401c9599ee366de`.
The 12 external revisions match the [shared catalog](#shared-build-catalog).
The [Rocky Host](https://github.com/instinctual/plank/actions/runs/51163108558),
[Ubuntu Client](https://github.com/instinctual/plank/actions/runs/51163100499),
[transport](https://github.com/instinctual/plank/actions/runs/51163157062)
and [privacy checks](https://github.com/instinctual/plank/actions/runs/51163163268)
passed on GitHub Actions. The packages are under
`artifacts/packages/candidates/1.8.4-linux-udp-send-buffer/linux/`.
Build evidence and recursive pins are in `artifacts/qualification/1.8.4-linux-udp-send-buffer/`.

| Package | Bytes | SHA-256 |
| --- | ---: | --- |
| `plank-client_1.8.4-linux-udp-send-buffer_amd64.deb` | 15,065,656 | `192fd5b4354ea69a81413e031312eec63aa0aa82eabe370b14b51d428d9cd7ea` |
| `plank-host-1.8.4-0.linux_udp_send_buffer.1.el9.x86_64.rpm` | 5,480,547 | `d431b7a167a3f6b8640848e4452e0c357feb3def44cc961c512f5d9d83a593b8` |

Both Linux endpoints request 2 MiB of send space on new QUIC sockets.
The [separate send policy](packaging/common/linux/10-plank-send-buffer.conf)
raises the ceiling for explicit requests independently of the existing
receive policy. Larger running ceilings and later administrator overrides
are respected. The [runbook](docs/development/build/release-build-runbook.md#native-transport-lifecycle-qualification)
lists startup log values and packaging checks. No wire, FEC, pacing or
Quinn queue changes. The Host can be upgraded independently for video.

The disposable Linux transport runner started with a 4 MiB send ceiling.
Both production sockets reported 4 MiB send and 8 MiB receive after Linux
accounting. The local capped check reported 425,984 bytes for each send
buffer and still connected. Package fixtures covered raising a low ceiling,
retaining a higher one and preserving administrator edits. Three synthetic
150 Mbps matrices recovered all 2,700 frames through 5% induced loss.
The worst per-phase p95 delivery was 7.964 ms. Hosted Mac transport
functionality passed with the existing OS send policy.

No live system was modified. A system-wide UDP error count alone cannot
identify the sending process. A real session comparison of blocked sends,
queue evictions, post-FEC loss and delivery latency remains open.

### 1.8.3 Mac Host sign-in

The [signed Host build](https://github.com/instinctual/plank/actions/runs/50704422651)
used `93a3cf1d3ccfd45458d3e48b53b94650022da9b0` on `macos-login-display`.
The 12 recursive external revisions match the [shared catalog](#shared-build-catalog).
The [privacy check](https://github.com/instinctual/plank/actions/runs/50704418050)
and policy tests passed. The GitHub-hosted Apple Silicon job used SDK 27.0
and a 26.7 deployment target. Notarization, stapling, Gatekeeper and cleanup
passed. The signing environment again permits only `main`.

LoginWindow can leave a secondary display grey even while the Host sends
every frame. The [sign-in worker](docs/architecture/macos-session-lifecycle.md#loginwindow-with-a-monitor-attached)
now binds the main display and its input mapping to the prepared canvas
generation. The desktop worker retains its usual display selection.
The synthetic tests covered source replacement, sleep, headless reuse,
ScreenCaptureKit fitting and input in the margins. The input fixture ran
4,502 checks without posting events.

- [Host PKG](https://github.com/instinctual/plank/actions/runs/50704422651/artifacts/17398315721)
  (6,657,155 bytes) is under
  `artifacts/packages/candidates/1.8.3-macos-login-display/macos/plank-host_1.8.3-macos-login-display_arm64.pkg`.
- PKG SHA-256 `b08719a64f990a70df597545b9815b69ae4864b65dff902311014a39cfdc0990`.
- Executable SHA-256 `2659ad6d15ad0190dd1cea89c8e429356c7af7bab1a2090814b78a59f18a644d`.
- Provenance and checksums are in
  `artifacts/qualification/1.8.3-macos-login-display/50704422651/`.

On macOS 27.3 the operator could see and use the login prompt with a
physical monitor attached. A desktop connection followed. Separately,
enabling desktop mirroring and restarting the desktop worker produced a
single workspace with PLANK as the main display. Check disconnect restoration,
unequal aspect ratios, headless sign-in and hotplug recovery. The identical
signed installer still needs macOS 26.7 validation.

### 1.8.2 performance statistics

The [candidate build](https://github.com/instinctual/plank/actions/runs/49378027886)
uses `0f03a8ac913b466d3c57694cba6f35c67fb67e1d`. The external revisions
match 1.8.1. The Qt Clients isolate changing values from the panel layout
and skip the extra readings while compact. Long text can still wrap.
Video buffering, hardware decoding, audio synchronization and Host code
are unchanged. The [UI check](https://github.com/instinctual/plank/actions/runs/49379597173)
passed and both renders were inspected.

See [Qt playback timing](docs/development/investigations/qt-presentation-timing.md)
for the baseline, measurements, clock limitations and remaining Host work.
The [signed Mac Client](https://github.com/instinctual/plank/actions/runs/49378103826)
passed notarization, stapling, Gatekeeper and cleanup. The original
signing policy permits only `main` again. Installed tests on macOS 26.7
and 27 remain pending.

The local catalog is `artifacts/packages/candidates/1.8.2-legacy-modernization/`.

| Client artifact | SHA-256 |
| --- | --- |
| Ubuntu amd64 | `7b62385114bd9f8546a9e47541d2565756eba0261aa7c2a9337f64130e023b00` |
| Signed macOS desktop Client arm64 | `6558231ebbd766e5de56d9a0ee6af3f93c027750011cf808df66c594e0e936c5` |
| [Unsigned native Mac pilot 142.1](https://github.com/instinctual/plank/actions/runs/49378027830) | `b4959bae1dec92075e55ca60bbcc426ad959a545a3e89ccd644b4c941add2642` |

The 216 policy tests, Ubuntu component, compositor, sanitizer and package
checks, and the Mac desktop checks passed. The Ubuntu upgrade changed
only the Client package and preserved the administrator configuration.
The running binary matched the one in the DEB with SHA-256
`09ad6e5e24ef46b096c35e1f91118e665abbf2f50c9128dc033a36afcd43466d`.

With the toolbar pinned and statistics expanded, the five-minute Ubuntu
retest recorded 130 queue drops in 17,948 frames (0.72%). The matched
1.8.1 setup recorded 0.58%. The new layout eliminated repeated draws in
the trace, but skips still exceeded 0.25%. The earlier 0.23% result was
with expanded statistics and the toolbar hidden. With both hidden, the
same session had 56 drops in 17,887 decoded frames (0.31%). All 11 matched
repeats had fewer drops than with both visible. Host processing time
varied considerably. See the [hidden comparison](docs/development/investigations/qt-presentation-timing.md#both-overlays-hidden-on-182).
The [Native10 handoff investigation](docs/development/investigations/qt-presentation-timing.md#native10-compositor-handoff)
matched 18,106 frames across three traces. Longer waits overlapped a
display counter read in Mutter and pending GPU work. The investigation
left Host code and settings unchanged. Defer further tuning unless a visible
issue recurs. The screensaver fallback to XShm returned to verified Mutter
capture on wake without a reconnect.

### 1.8.1 desktop playback

The [desktop build](https://github.com/instinctual/plank/actions/runs/49367651123)
uses `70276d3408ad8744c4d9512a1a10171ef676d700`. The external revisions
match [1.8.0](#180-desktop-candidate). Qt's Ubuntu and macOS desktop
Clients apply updated readouts after a live frame reaches the video items
and before scene synchronization. Hidden readouts keep the latest values
for reveal. A single 50 ms deadline handles stationary desktops. New
samples cannot postpone that deadline. Interactive controls still update
immediately. Queue capacity, decoding, audio timing and the wire format
are unchanged.

The 216 policy tests and the hosted desktop jobs passed. The Ubuntu
readout test ran offscreen, in the compositor checks and with sanitizers.
The presenter test checks that qualification and retired frames cannot
trigger live readouts. The Mac tests cover the redirected Qt scene and
Metal windows. The [signed Mac Client](https://github.com/instinctual/plank/actions/runs/49367824552)
used the same source revision. Its notarization, stapled ticket, Gatekeeper,
runner cleanup and checksum checks passed. The exact branch rule was
removed after admission and signing access was verified as `main` only.
The automatically built native Mac pilot is a separate ZIP.

The Ubuntu candidate was upgraded in place from 1.8.0 on the authorized
test Client. The APT transaction only changed PLANK Client. The packaged
binary matched the running executable, the existing administrator policy
was unchanged and the Wayland launcher started without a user service.
The executable SHA-256 is
`806b08e6daca2b520cacdf62d19a9955eeb0df05978dc4ca77ed3afd4db4497f`.

The local catalog is `artifacts/packages/candidates/1.8.1-legacy-modernization/`.

| Client artifact | SHA-256 |
| --- | --- |
| Ubuntu amd64 | `3a12bb0e0c850e3752ef25254ee9ccf86769b7f73cd2da137d29ea0ab35ee4ff` |
| Signed macOS desktop Client arm64 | `15b8778153883445394e343cc726ca679ae5b27e70b686b7781623d9cac8a855` |
| [Unsigned native Mac pilot 141.1](https://github.com/instinctual/plank/actions/runs/49367650750) | `89ee488c6b5c58d83f987368536b8a2414b4b7f396da0fb35b7167df78592019` |

**Installed Ubuntu retest** · Three fresh five-minute windows repeated the
[1.8.0 loop](#180-desktop-candidate) at 5120×2160 and 60 fps using Native
X11, HEVC 10-bit 4:4:4. The test order was hidden, both visible, then
toolbar only. All averaged about 72 Mbps and 60 decoded fps with no
unrecovered loss or receive overflow. One second of Client reporting was
missing in the both-visible pass. The hidden state was inferred from the
absence of readout signals and the operator's observation at the end.

| Visible overlays | Decoded | Queue drops | Drop rate | Presented fps | Mean queue ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pinned toolbar and Performance Statistics | 17,879 | 168 | 0.94% | 59.44 | 1.21 |
| Pinned toolbar only | 17,948 | 39 | 0.22% | 59.87 | 1.74 |
| Both hidden | 17,925 | 25 | 0.14% | 59.92 | 8.11 |

The independent traces omit startup and teardown. Toolbar-only redraws
of a previous picture fell from 193 to zero. All 353 toolbar signals
arrived within 1 ms of the video item receiving a frame. Hidden redraws
fell from 52 to zero. With both overlays visible, the count fell from
273 to 137. Each remaining redraw came within 25 ms of a statistics
update, even though all 297 updates coincided with video delivery.
Aligning the bitrate pattern across 11 repeats gave fewer drops on 1.8.1
in all 11 for toolbar-only and hidden playback and in nine with both open.

Host processing time varied. With both overlays hidden, mean queue time
rose from 1.55 to 8.11 ms while mean Host processing fell from 11.56 to
6.68 ms. These counters do not establish end-to-end latency. The 1.8.2
investigation adds frame-level timing and a separate expanded panel pass.

### 1.8.0 desktop candidate

Branch `legacy-modernization` began at `803b36b998c3f159acfdf1b2950d6b0be5690255`.
The desktop in-app changelog is updated. The plain-text release history
stays unchanged until release preparation. No tag, TestFlight upload or
workstation installation was part of this packaging run.

- The Qt Clients use a single decoder pull path. Input waits for space with a
  deadline. Disconnect wakes a throttled keyframe request. Startup unwinds only
  completed stages and leaves caller callback tables intact. The retired
  connection-quality callback had no producer, so its inactive preference is
  gone. Live transport statistics and automatic reconnect remain available.
- The Client retains up to four standard 1 MiB frame buffers per session.
  Decoder references prevent premature reuse. Oversized frames bypass the
  cache. The assembler checks the parameter sets and first random-access
  picture, then retains its remaining slices together.
- The Linux Host tests the three negotiated NVENC profiles privately and reuses
  one NvFBC display across probes. Native X11 can independently qualify HEVC
  10-bit. Linux 4:2:0 probes, unused CUDA conversion code and asynchronous
  encoder hooks are gone. The macOS Host's 4:2:0 profile is unchanged.
  CUDA conversion still completes before surface submission. Display readiness
  now wakes the encoder, event reads are synchronized, and removing a packet
  no longer shifts every waiting packet.
- The [macOS Host](docs/architecture/macos-native-video.md) tries live
  VideoToolbox rate changes and verifies both limits before using the result.
  It can rebuild the selected hardware profile if needed. A full control queue
  delays the latest bitrate confirmation. An idle keyframe request can reuse
  the last complete image. A transport failure during authorized input or key
  repeat follows the existing one-use recovery path.
- No wire values or encoder quality settings changed. Linux capture fixtures
  select only the Rocky build. The [architecture notes](docs/architecture/upstream-integration.md)
  describe the integrated sources.

**Verification** · All 216 CI policy tests and ten standalone streaming
tests passed. The streaming tests also passed under ASan/UBSan and TSan.
A local TSan fixture reproduced a race between Host event publication and
inspection on the baseline and passed after synchronization. Concurrent
decoder retention and deliberate refreshes ran for 75,000 synthetic frames
per sanitizer run. The bytes delivered for the five product test bitstreams
matched 1.7.14. The desktop package checks exercise those same samples.

**Isolated measurements** · The control worker stopped in 76–110 µs with a
second refresh pending, down from about 974 ms on 1.7.14. During a simulated
150 ms display startup, the old wait loop used 149.6 ms of thread CPU time
and the new wait used 0.16 ms. Neither measures a complete session.

**Ubuntu presentation** · A 5120×2160 60 fps Native X11 HEVC 10-bit 4:4:4
loop delivered 60 decoded and 59.26 presented fps over 15 minutes. The
Client counted 673 skipped frames, with no receive overflow or unrecovered
FEC gaps during that interval. Qt measures the primary window's swap signal.
Panel scan-out was not measured.

Three five-minute passes in the same session repeated a roughly 26-second clip.
Each pass started a new timing trace. The table counts complete Client
reporting intervals inside each window. One interval of about a second was
missing in the toolbar-only pass. All decoded about 60 fps at 72 Mbps with no
unrecovered video loss or receive overflow.

| Visible overlays | Decoded | Queue drops | Drop rate | Presented fps |
| --- | ---: | ---: | ---: | ---: |
| Pinned toolbar and Performance Statistics | 17,930 | 294 | 1.64% | 58.99 |
| Pinned toolbar only | 17,858 | 217 | 1.22% | 59.24 |
| Both hidden | 17,945 | 90 | 0.50% | 59.70 |

Independent timing traces covered about 299 seconds per pass, excluding
probe startup and teardown. All 292, 221 and 83 observed skips happened
when two frames reached the video item before Qt synchronized the scene.
The toolbar-only and hidden passes redrew the current image 193 and 52
times respectively, all within 25 ms of toolbar telemetry updates.
Aligning the clip by bitrate showed fewer skips in 9 of 11 repeats after
closing the panel and in all 11 after hiding the toolbar. Host processing
time also varied. These observations are a baseline for testing 1.8.1.

The table shows median microseconds per frame across three optimized local
runs. Each iteration filled a 512 KiB HEVC keyframe or 128 KiB delta and
submitted, polled and completed it immediately. The 3,600-frame runs used
one payload allocation after the change, down from 3,600. A live decoder
can hold multiple frames and require additional allocations.

| Frame mix | 1.7.14 | 1.8.0 |
| --- | ---: | ---: |
| 600 keyframes | 625.64 | 18.79 |
| Keyframe every 120 frames | 7.04 | 4.18 |
| One initial keyframe in 3,600 frames | 2.05 | 2.89 |

**Build sources** · GitHub checked each affected product on the branch.
The 12 [external revisions](#shared-build-catalog) match the previous baseline.
The candidate and verification directories are
`artifacts/packages/candidates/1.8.0-legacy-modernization/` and
`artifacts/qualification/1.8.0-legacy-modernization/`. Run
`sha256sum -c SHA256SUMS` in each.

- [Rocky Host](https://github.com/instinctual/plank/actions/runs/49340193117)
  used `656a4efa3d7313d20795d9c70d317888ea6246dc`. The
  [focused Rocky checks](https://github.com/instinctual/plank/actions/runs/49336283663)
  preceded packaging. The final RPM job ran both normal and sanitized
  capture tests, including display handoff. USB/IP remains optional.
- [Qt Clients](https://github.com/instinctual/plank/actions/runs/49340016054)
  used `f394040156a0892fff9b61f9c46d406f0b0a9912`. The Ubuntu package and
  unsigned Mac build ran the shared checks against their own linked streaming
  library.
- [Signed macOS desktop Client](https://github.com/instinctual/plank/actions/runs/49344304022)
  used `23fca7c83a44454c9b73a06cac732a11e6f32cc1`. The Client sources
  match the unsigned check. All five video samples passed. Apple accepted
  notarization, the stapled ticket validated and Gatekeeper accepted the PKG.
  The runner removed temporary signing material. The exact branch permission
  was removed after job admission and the original `main` rule was verified.
  The downloaded Apple Silicon installer targets macOS 26.7 and newer.
- [Mac Host checks](https://github.com/instinctual/plank/actions/runs/49360583944)
  used `089063bbc59fe6d7669b71b7369f1e1290ee6068`. All 12 input and
  26 session scenarios passed. The capture tests used real pixel buffers
  and a simulated encoder for live update, partial and rejected rate changes,
  forced idle recovery, overlapping timestamps and blanking.
- The [signed macOS Host](https://github.com/instinctual/plank/actions/runs/49362198768)
  used the same `089063bbc59fe6d7669b71b7369f1e1290ee6068` revision.
  Its macOS 26.7 installer passed notarization, stapling, Gatekeeper and
  checksum verification. Signing cleanup passed and the environment again
  permits only `main`. The installer has not been deployed.
- [Native clients 140.1](https://github.com/instinctual/plank/actions/runs/49336400794),
  [Setup 98.1](https://github.com/instinctual/plank/actions/runs/49336406252)
  and [Linux relay packages](https://github.com/instinctual/plank/actions/runs/49336395391)
  used `4db8d80c067ddca2a4565795ed75480dde9aa09d`. Their application
  sources are unchanged since that commit. The Apple builds in this group
  were unsigned.

| Candidate | SHA-256 |
| --- | --- |
| Rocky Host x86_64 | `82fb292d205f5d2d0e9e7fe74132d2ed3c6dc1994708bffff2eb59ede181a12b` |
| Ubuntu Client amd64 | `7a5546d5a5a2aa7fe8088523e8ae5c7b9de1e66cafff0fe7dba97cefe8c643f5` |
| Signed macOS desktop Client arm64 | `69fddd58d1cc094f2fbfe75d9d259b29095f1d7cf5342972e764a2ab3fc55eca` |
| Signed macOS Host arm64 | `2254f51679960c494b027277b3129f468036fd0993f9a5916a7877aad4d6d859` |
| Native Mac pilot | `bde4a1d8280e694a1d991eb1f444297fbb6cb19a8877bc96c48bab0ea8551b28` |
| Vision | `730a864d684efc445b2bcdd054282f35d44199d93b3e7afef400c56e07154b45` |
| iPad | `6a2c3fa0914ea3d9be83fbbe5bfa4fc6ec4d506ebd5f288779894e29a8229bcb` |
| Relay Setup | `8d21a31e6f54ea77996c78678c152abd30ffd10956a937d3eb0d543d4c2e4ff5` |
| Debian 13 relay arm64 | `0fe4318752c82a7bb22192694867974be1f61626967ca31af0e860f7b554a242` |
| Ubuntu relay amd64 | `9b2d5fdf6fafd3451bfa1e84bbfc066798bf4ee7549a503891e74224a056776a` |

**Pending on hardware** · Confirm cold startup, NvFBC and Native X11 including
login handoff, all three Linux profiles, live bitrate changes, loss recovery
and reconnects on a qualified NVIDIA 595 Host and Intel Client. On both Mac
Host profiles, check slider changes during motion and stills, keyframe recovery
on an idle image, reconnect during key repeat, audio, mouse and Wacom. Check
the same signed Host and Client packages on macOS 26.7 and 27. No end-to-end
latency, GPU load or frame-rate improvement is established by these tests.

### Internal TestFlight 1.7.14

[PLANK Vision 139.1](https://github.com/instinctual/plank/actions/runs/49238711506)
used the exact [main build commit](https://github.com/instinctual/plank/commit/86818c5372a95f5b95c3d34a5470e681b097a333).
The upload receipt confirms `VALID`, `INTERNAL_ONLY`, the configured internal
group assignment and `IN_BETA_TESTING`. The existing export policy passed.
The archive before signing had SHA-256 `0f7c6f00a3450e6ca1cd221886522f86f9f1b0cc9b9de6dae7d1c1871fa31072`.
Its device and delivery receipts are under `artifacts/qualification/1.7.14/49238711506/`.

Only Vision was submitted. Relay Setup remains on the last internal build.
The external groups, public release and installed Dev apps did not change.
Use the Dev apps for ongoing work unless a new delivery is requested.

### Native session takeover

The [Vision connection guide](apps/apple-client/visionos-native/README.md#connecting)
covers the shared prompt. Work started from `83715ec644d50e1ee8eb1d7420009b5b9c0f1f85`.
Source `345249051acc5b105f9e78f0cdb8926537f9052e` adds **Take Over**
and **Cancel** in Vision, the iPad pilot and the native Mac pilot.
The original report involved a macOS Host. Both current Host protocols
already support this feature. Neither Host requires an upgrade for it.

The native HTTPS fixtures passed against isolated Mac and Linux responses.
They checked the stream ID on Mac, negotiated feature and exact launch
conflict on Linux, cancellation, timeout, stale approvals, a change of
Host key and repeated conflicts. Automatic reconnects and saved
logins cannot approve a takeover.

Vision Dev 1.7.14 (24) was signed, installed and verified on the paired
headset. The existing Relay Dev and Linux relay support this test unchanged.

All six feature branch workflows passed. [Native 137.1](https://github.com/instinctual/plank/actions/runs/49235971690)
verified Vision, the iPad pilot and the native Mac pilot.
[Setup 96.1](https://github.com/instinctual/plank/actions/runs/49235971486)
and [both Linux relay packages](https://github.com/instinctual/plank/actions/runs/49235971528)
passed the shared version checks. The 12 external revisions match the
[shared catalog](#shared-build-catalog). Check `SHA256SUMS` in both
`artifacts/packages/candidates/1.7.14-dev-native-takeover/` and
`artifacts/qualification/1.7.14-dev-native-takeover/`.

| Product | Build or architecture | SHA-256 |
| --- | --- | --- |
| Vision, unsigned | 137.1 | `82d312c7632c209f79088b33bca5f2513e0ea3273822b2cf3c703645cf121df9` |
| iPad, unsigned | 137.1 | `145300ef35acfa8aa7962c5729679cfaff6f6addaa8fa09f3c2394c6b5c71747` |
| Native Mac pilot, unsigned | 137.1 | `f4f9896ff096b8e92875a7f3e91bde6462e8027ba0c77487a0f1532daa9458f0` |
| Relay Setup, unsigned | 96.1 | `5bbe39104656a89c39f091fb867c2b65b2a73e77d72637b7ff685bfc2faff0dc` |
| Debian 13 relay | arm64 | `78f5f332ebd016cc5cca0a2ac4aeb3b5abf2339e0ef46c204a416bddbd8562e5` |
| Ubuntu 26.04 relay | amd64 | `ad3823ee79886a7b99985f22e76d38600135c82bf53eb4d17bfc152a9da31221` |

**Pending live check** · Keep a desktop open on a second client. Use the same
account to connect from Vision Dev and cancel. The other client must keep
streaming. Sign in again, confirm the transfer and check the original
desktop and apps. The displaced client should report the transfer and
stay disconnected. Repeat independently on Linux.

### Live USB tests

`main` fast-forwarded to `22368293588cb0d205ebd85488dee6d64b8859cb`
from `dev-relay-auto-input`. Only the handoff notes changed after the
verified build 26 source. The installed ARM64 relay and Relay Dev share
version 1.7.13. The new Vision build does not require a relay upgrade.
The [relay handoff](apps/avp-relay/HANDOFF.md#live-device-previews-in-1713)
covers hardware results and remaining checks.

All six workflows passed at `5c51e1fc3baef7d01973749315b9eeb3b877826f`.
[Both Linux packages](https://github.com/instinctual/plank/actions/runs/49226976752)
passed install, upgrade and removal. All 75 installed program files and
nine retained settings and identity files matched on the ARM64 relay.
All four services were active. [Native 136.1](https://github.com/instinctual/plank/actions/runs/49226976695)
passed on Vision, iPad and the native Mac pilot.
[Setup 94.1](https://github.com/instinctual/plank/actions/runs/49226976809)
passed device, simulator and Mac checks. Both Apple workflows were unsigned.
The 12 external revisions match the [shared catalog](#shared-build-catalog).

Relay Dev build 26 was signed and installed separately from
`9f1456a2168b8d4ea0b3069a415a3bddc28049a1`. This update changed
Setup typing and documentation. Linux runtime code is unchanged.
[Setup 95.1](https://github.com/instinctual/plank/actions/runs/49228300938)
passed device, simulator and Mac checks at this revision. The unsigned
archive SHA-256 is `32246566cc3c8664c5fb79e002c39bce0ca1a1a09ee945ef3b1225f12baa440d`.
The installed app uses the separate Dev signing identity.
All five workflows passed. The [Linux rebuild](https://github.com/instinctual/plank/actions/runs/49228300941)
changed just the bundled guides and source record on both architectures.
The installed and catalogued packages below remain the original verified builds.

Run `sha256sum -c SHA256SUMS` in both
`artifacts/packages/candidates/1.7.13-dev-relay-auto-input/` and
`artifacts/qualification/1.7.13-dev-relay-auto-input/`.

| Candidate | SHA-256 |
| --- | --- |
| `linux/plank-avp-relay_1.7.13_amd64.deb` | `1b884b52534d5c13fec2e82328adf0d3309098902dfa623e4dfb008e06d9642f` |
| `linux/plank-avp-relay_1.7.13_arm64.deb` | `72acbe5b9ffd7182640217dea36c0951dbdc807eb76145a3a430f0f61147a0a0` |
| `macos/plank-native-macos-1.7.13-dev-relay-auto-input-136.1-unsigned.zip` | `82bbfc4b1d1d6da42bf99645f1024752e1ffe83a551a089f3143b3fe66852a45` |

### Automatic relay input

The [Linux build](https://github.com/instinctual/plank/actions/runs/49220489632)
from `16e7709de372614b0d0eb1d678c3fae93a9fbf63` passed both clean install,
upgrade and removal jobs. The two later Swift corrections are in
`924eac17db6a0ca8f9e676b92dd8001b7b243a4a`. The
[Apple clients](https://github.com/instinctual/plank/actions/runs/49220618509)
passed for Vision, iPad and the Mac pilot (134.1). [Setup 91.1](https://github.com/instinctual/plank/actions/runs/49220618529)
passed device, simulator and Mac checks. All external revisions match
the [shared catalog](#shared-build-catalog).

The local catalog is `artifacts/packages/candidates/1.7.11-dev-relay-auto-input/`.
Verify `SHA256SUMS` there and in `artifacts/qualification/1.7.11-dev-relay-auto-input/`
for packages and receipts respectively.

| Candidate | SHA-256 |
| --- | --- |
| `linux/plank-avp-relay_1.7.11_amd64.deb` | `1ee604551320c513ae967c0bdf3c840bce3a480af9c77fdd2c9c9066307f3037` |
| `linux/plank-avp-relay_1.7.11_arm64.deb` | `d29be14482ebd63bbc4f08b3bc28b71ff750002048fe9e115a04c037c62a48c7` |
| `macos/plank-native-macos-1.7.11-dev-relay-auto-input-134.1-unsigned.zip` | `02b3ad5b8de091307329a3673e0eb58a1dee74490973034159e3d076984f838f` |

Installed and verified the two matching Dev apps and ARM64 relay.
The headset owner can move a device between ports without repeating
approval. In Vision the bookmark still opts in separately for each USB
device. The pen icon opens **Devices**. The headset mouse slider no
longer changes USB relay mouse movement. See [the relay checks](apps/avp-relay/HANDOFF.md#automatic-device-selection-in-1711).
No TestFlight delivery or publication for 1.7.11.

### Internal TestFlight 1.7.10

Both protected workflows used [`be53984f7fc12400841d6fce1b62d0b73481812b`](https://github.com/instinctual/plank/commit/be53984f7fc12400841d6fce1b62d0b73481812b)
on `main`. Only Markdown changed after the Linux relay candidate build.
On December 13, 2026, App Store Connect confirmed each exact build as
`VALID`, `INTERNAL_ONLY` and `IN_BETA_TESTING` in its configured internal
group. Both upload receipts match the corresponding archive and executable.
The checksums below cover the archives before signing. See
`artifacts/qualification/1.7.10/<run-id>/` for the receipts.
External testing and the published release are unchanged.

| App | Build | Archive SHA-256 |
| --- | --- | --- |
| PLANK Vision | [132.1](https://github.com/instinctual/plank/actions/runs/49216052626) | `3291e7c2194a548b34ff08628d50bca6980a95a7e71a2b58b79610287a34231a` |
| PLANK AVP Relay | [89.1](https://github.com/instinctual/plank/actions/runs/49216055539) | `1fe106deaebe6216d25f8d4de445581036898f5ecceffc5cb1f0c3cee5d61694` |

The two development apps were also signed, installed in place and verified
on the paired headset as 1.7.10 (22). The installed production apps were
unchanged. Use matching app pairs. Dev and TestFlight have separate
identities, and USB approval stays with the selected Vision identity.

### Relay devices and Vision sessions

Candidate source [`bb74667e060fa60fcf32cf6c09d2518db9ce6c7d`](https://github.com/instinctual/plank/commit/bb74667e060fa60fcf32cf6c09d2518db9ce6c7d)
on `dev-relay-input` uses the [same external revisions as 1.7.9](#shared-build-catalog).
All six push workflows passed. The [native builds](https://github.com/instinctual/plank/actions/runs/49214858523)
verified Vision, iPad and the native Mac pilot, including 37 focus checks
and the keyboard, mouse, unplug and stale route tests. The
[Setup builds](https://github.com/instinctual/plank/actions/runs/49214858587)
covered the device, simulator and Mac preview. Both
[Linux relay packages](https://github.com/instinctual/plank/actions/runs/49214858476)
passed installation, upgrade and removal checks.

The candidate catalog is `artifacts/packages/candidates/1.7.10-dev-relay-input/`.
Run `sha256sum -c SHA256SUMS` there and in
`artifacts/qualification/1.7.10-dev-relay-input/` for package and receipt checks.
The unsigned Vision, iPad and Setup archives remain in Actions. Each archive,
executable and package was checked against its build receipt.

| Product | Build or architecture | SHA-256 |
| --- | --- | --- |
| Vision | 131.1 | `b0ad12bf384a674c7caf9a66da7816161f07da72dd2d01f6a05cb668383d58fc` |
| Relay Setup | 88.1 | `a41a4c2871d5982cb09d3dcd9307b3d9d333b8bdb19cec7cef8d369e089316e2` |
| Linux relay, Debian 13 | arm64 | `3116971ec31327c61016ca035f4fbb1c841f2b8532c95fa32bbea067d0f04008` |
| Linux relay, Ubuntu 26.04 | amd64 | `3e533db2a0c472473dd3d802b371d3da08e77f8d914c108a87b2782ece53b691` |
| Native Mac pilot | 131.1 | `3895061876f73b0441e618c6f3d4013334f80f67d53fc4a57c0cda81698d69c9` |
| iPad pilot | 131.1 | `45883cef5392d8dd6bf0e03a2eed87a5f4806d39d93d208a27f2fb4545411f6c` |

[Vision](apps/apple-client/visionos-native/README.md#work-with-two-desktops)
opens separate desktops for different workstations. Only the selected
desktop receives input and plays audio. The Apple clients share the
relay codec and input handling. The headset owns the multi-window UI
and per-bookmark USB switches because it shares its approval identity
with Setup. Existing Wacom preferences are preserved. Neither workstation
Host requires a new protocol.

**Next check** · Follow the [two-desktop hardware test](apps/avp-relay/docs/complete-relay-installation.md#check-input-across-two-vision-desktops).
The [relay handoff](apps/avp-relay/HANDOFF.md#relay-input-1710)
records the isolated and installed checks. Physical keyboard, mouse and
Wacom input across two live desktops still needs verification.

### Bookmark changes in PLANK 1.7.9

Built from [`8589b2648fe9a83519b5dc2ff5d95906377c938b`](https://github.com/instinctual/plank/commit/8589b2648fe9a83519b5dc2ff5d95906377c938b).
The desktop Clients and Vision now use bookmarks for workstation selection.
The empty desktop launcher prompts for a hostname or IP address. Saved
bookmarks keep independent names, display settings, identity and address.
Direct status checks still report occupancy and the optional session user.

The Linux Host no longer advertises itself through Avahi. The packaged
`host.conf` omits the discovery section. An older customized file may log an
unknown setting without blocking startup. There is no migration. The desktop
Clients build without Git submodules. The [12 remaining external revisions](#shared-build-catalog)
belong to the Linux Host. The two Linux tablet relay packages still use Avahi.
The native apps retain Bonjour for their accessories.

**[Wake PC](docs/user/client-interface.md#wake-an-offline-workstation)** ·
The launcher names the selected bookmark while sending. After
the relay accepts the request, the notice stays for five seconds and fades
over 250 ms. Normal polling updates the message if the workstation comes
online. Errors stay visible until dismissed.

The [original Wake PC checks](https://github.com/instinctual/plank/actions/runs/49183791010)
and the builds from main tested the empty TCP request, relay errors, status
updates, a second request during the fade and manual dismissal. The Qt
preview used simulated bookmarks to check scrolling, long names, clicks
over a row and closing the launcher. No real workstation was woken.

**Next checks** · On Ubuntu and macOS, check the empty launcher with a
fresh test profile. Reopen two bookmarks for the same Host and verify that
each keeps its own settings. With Wake PC enabled by policy, choose an
authorized offline bookmark. Confirm the message names that bookmark and
the row shows Online only when the Host answers. On Vision, verify that a
paired tablet relay still connects with the Setup app closed.

### Current desktop packages

[PLANK 1.8.5](https://github.com/instinctual/plank/releases/tag/v1.8.5) was published on December 24, 2026.
The annotated tag `v1.8.5` and all six installers use
[`cd6c19bbcf527ee267b7405e8db529e95e929bcc`](https://github.com/instinctual/plank/commit/cd6c19bbcf527ee267b7405e8db529e95e929bcc)
on `main` and the [12 external revisions](#shared-build-catalog).
The [release notes](docs/releases/1.8.5.md) cover Mac sign-in, Client
window teardown, Linux UDP buffers and Rocky Host provisioning.

- Rocky 9.7 (GCC 14.2.1) passed the NVENC, Native10 and RPM checks in
  319 seconds. All three 900-frame, 150 Mbps loss tests reported
  zero proxy socket drops and zero unrecovered frames. See the
  [isolated configuration tests](#185-rocky-host-factory-configuration).
- Ubuntu 26.04 (GCC 15.2.0, Qt 6.10.2) passed the Client tests and package
  gates in 630 seconds. The DEB includes the expected send and receive
  policies, private FFmpeg 9.0.3 and no user service or autostart.
  The compiler caches reported 552 hits and 55 misses on Rocky, 333 hits
  and 96 misses on Ubuntu, and three nonfatal Rocky compiler cache errors.
  Neither cache reported read or write errors or timeouts.
- The two relay DEBs passed package, installation, upgrade and removal
  checks on Ubuntu 26.04 AMD64 (GCC 15.2.0, 241 seconds) and emulated
  Debian 13 ARM64 (GCC 14.2.0, 1225 seconds). No physical relay
  was updated.
- Both Mac PKGs target Apple Silicon on macOS 26.7+ and used Xcode and
  SDK 27.3. The Mac verified this source bundle before building from
  clean worktrees. SHA-256 `2fcd0e3b0bf2025f21fcbf73759c2dc94b31c16a16c993a919ed0e4af1e454fb`.
  The first job completed Host verification, then the Client timed out
  entering fullscreen (391 seconds total). The same fixture failed again
  while the desktop was locked. It passed unchanged after unlock on the
  headless builder.
  The verified Host was collected separately from the original job.
  The clean Client retry took 421 seconds. Both PKGs passed signature,
  notarization, stapling and Gatekeeper checks. See the
  [headless build procedure](docs/development/build/local-apple.md#signed-mac-installers).
- The [unsigned Mac checks](https://github.com/instinctual/plank/actions/runs/51657032430)
  passed at the same revision, including fullscreen, display restoration,
  88 installer checks, three cross-user HTTPS handoffs and the negative
  control. [Linux and Mac transport](https://github.com/instinctual/plank/actions/runs/51657119894),
  [clipboard](https://github.com/instinctual/plank/actions/runs/51657032499)
  and [privacy](https://github.com/instinctual/plank/actions/runs/51657032451)
  passed. The hosted Mac transport job covers functionality. The separate
  Mac timing run remains pending. The verified `sender-timing` executable
  and manifest are under `cd6c19bbc/transport/` in the qualification directory.

The operator approved publication with [hardware checks](#hardware-checks-still-open)
and extended playback pending. The local catalog is
`artifacts/packages/releases/1.8.5/`. In `artifacts/qualification/1.8.5/`,
`cd6c19bbc/` holds the qualification records and `publication/` holds
the public manifest, notes, checksums and download proofs. The Linux
packages have no embedded package-manager signatures.

The draft and published downloads matched all nine expected files.
The changelog matched the tagged source byte for byte. The
[GitHub-signed record](https://github.com/instinctual/plank/commit/3915e678710081ff1390119975601265763e60da)
matches [SHA256SUMS](docs/releases/1.8.5.sha256).

| Public download | Bytes | SHA-256 |
| --- | ---: | --- |
| `CHANGELOG.txt` | 12,006 | `418a4854f8fac15af255e6dc6bfaaf05a438b1bd032cc859cbc0e62a1c951390` |
| `SHA256SUMS` | 739 | `3700eeadfcf3247e222b73b1a479e5627f43c1f89e2cae63dbea1295eeb18d8e` |
| `manifest.json` | 8,359 | `b6b33b6098013b485a13528e1631a98a9a991b37bbaed037fa93ced1ba5489f8` |
| `plank-avp-relay_1.8.5_amd64.deb` | 607,028 | `5cde7855ea38018ad6a8e77ed2d6d8496a2f3fc4befcf84c3e4269fa62bdeaa2` |
| `plank-avp-relay_1.8.5_arm64.deb` | 524,440 | `b22c1b2ccaf393337793ad8674f47dda33a06b8a060d971f58f28de871dd6f57` |
| `plank-client_1.8.5_amd64.deb` | 14,427,284 | `2aa42515f1fa07ad6ae240f67c0945968d4463baa77fb45b024087e0d872b372` |
| `plank-client_1.8.5_arm64.pkg` | 71,170,896 | `c9ba7b14fe2350f80368f028724a0dad41e1fcd6aef563a3dc4b828ed5b078c4` |
| `plank-host-1.8.5-1.el9.x86_64.rpm` | 5,483,577 | `67ed121369a9cc1a120d042f260c2c7c0c8c431ed1c6f8728b278f6ec2e70cb0` |
| `plank-host_1.8.5_arm64.pkg` | 6,658,806 | `bb6a9f5cb7e5951fd4c9e7350c370f31ecd3c4e2244e7ced137356961917e393` |

[Native Apple](https://github.com/instinctual/plank/actions/runs/51657032395)
and [Relay Setup](https://github.com/instinctual/plank/actions/runs/51657032378)
passed at the same source. The native build used Xcode 27.1, Rust 1.99.1,
SDK 27.0 for Vision, Relay Setup and Mac, and SDK 27.1 for iPad. Archive hashes,
bundle metadata, executable hashes and matching device debug symbols were
verified. The native Mac pilot is in the local catalog only.
TestFlight is unchanged.

| Unsigned output | Build | Bytes | SHA-256 |
| --- | --- | ---: | --- |
| Vision | 148.1 | 12,500,752 | `70d54e4450a5a5cef4fa63e1652ab48642e517b69cf1cee5ff887d4808adbb69` |
| iPad pilot | 148.1 | 9,091,322 | `8e9a9036ef2e5ff2d1e2cfd3898b85d61bfe7fd8f86e4d9c9af095ee8d34231f` |
| Native Mac pilot ZIP | 148.1 | 8,145,754 | `e82e1a97033b2c8e5b5249f02fd91118ec00674b22f78a5117d903109c4d2bc1` |
| Relay Setup | 103.1 | 9,551,382 | `63bcbda0d74da193ba55f4b34ec282ecebe728c0dfb90346b59fea3bda36638d` |

See the [1.8.2 record](https://github.com/instinctual/plank/blob/cd6c19bbcf527ee267b7405e8db529e95e929bcc/HANDOFF.md#current-desktop-packages)
for earlier installers and checksums.

### Internal TestFlight 1.7.9

The two protected workflows used [`c3d616a172299cc4382aff52666a6544cad2fca5`](https://github.com/instinctual/plank/commit/c3d616a172299cc4382aff52666a6544cad2fca5)
on `main`. Only the handoff files changed after the desktop package build.
On December 13, 2026, Apple confirmed both uploads as `VALID`, `INTERNAL_ONLY` and
`IN_BETA_TESTING`. Each workflow verified its build in the configured
internal group for that app. Neither build was submitted for external review.

Relay Setup 85.1 stopped before upload confirmation. The full workflow retry
produced 85.2. The SHA-256 values cover the device archives before signing. The archive
and TestFlight receipts are in `artifacts/qualification/1.7.9/<run-id>/`.

| App | Build | Archive SHA-256 |
| --- | --- | --- |
| PLANK Vision | [127.1](https://github.com/instinctual/plank/actions/runs/49202510569) | `654f47f6512d8a25a0112628fb2af7ef6ea90756d88046994df4d940f67be2ed` |
| PLANK AVP Relay | [85.2](https://github.com/instinctual/plank/actions/runs/49202513129) | `e6dc300719592bb6521602013e4210edb97a3dc940260a9537c9b4713c9bb804` |

The [previous TestFlight record](https://github.com/instinctual/plank/blob/c3d616a172299cc4382aff52666a6544cad2fca5/HANDOFF.md#internal-testflight-177)
covers Vision 121.1 and Relay Setup 81.1 on 1.7.7.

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
sign-in, two display requests and one launch. Expired tokens and unrelated
conflicts stop the attempt. Only an authenticated active-session conflict
can offer [explicit takeover](#native-session-takeover).
No Host or protocol changes are required.

On a Mac with physical screen mirroring enabled, reconnect during display
restoration. Check that a transient 503 on the same worker needs only one
sign-in. Test Cancel and Quit during the wait, then confirm that another
active session still requires explicit takeover. Repeat a headless reconnect.

### External TestFlight 1.7.5

App Store Connect confirmed on December 13 that both uploads from
[`94f42fce4`](https://github.com/instinctual/plank/commit/94f42fce4f7cffe1393ac3f13c22552a2e5d4128)
are valid, assigned to an external group and `WAITING_FOR_BETA_REVIEW`.
Check approval and group membership again before announcing access.
The older Vision 1.7.2 (64.1) review has no external group attached.

| App | Build | Archive SHA-256 |
| --- | --- | --- |
| PLANK Vision | [115.1](https://github.com/instinctual/plank/actions/runs/49081855848) | `bf0ae964ad440fea37cd1579d2d975edb7356df45733289afed6f791151252bd` |
| PLANK AVP Relay | [76.1](https://github.com/instinctual/plank/actions/runs/49081858195) | `60f092fe96baecbbd65895c626970e43e5fb5941af4d07b59868683e5ddc5496` |

## Native Apple clients and Setup

[PLANK Vision](apps/apple-client/visionos-native/README.md), the iPad pilot
and the native Mac pilot share [Swift code and tests](apps/apple-client/shared/).
All three require exact-profile VideoToolbox hardware decoding. Linux streams
use full-range identity GBR and Mac streams use full-range BT.709.
Check each profile on the target device. The native Mac pilot has a separate
identity and bookmarks from the Qt desktop Client.

The [native build guide](docs/development/build/apple-native-builds.md)
covers unsigned builds, development installs and TestFlight. Standard builds
select the three physical targets. Vision delivery needs the device archive
and shared tests. Setup has its own workflow and simulator check. Use the
[external testing procedure](docs/development/build/apple-native-builds.md#external-headset-testers)
for an authorized external upload. An internal-only build cannot be used
for that group.

### PLANK Vision behavior

- **Sign-in** · Simultaneous Password AutoFill into empty fields submits
  once. Enter manually or press Return when fields fill separately. On
  Linux, the initial display change and the greeter handoff each allow
  one renewal within the same 45 seconds. The latter requires a confirmed
  transition to a new worker on the same pinned Host. The desktop opened
  automatically on the headset with [Dev 10](https://github.com/instinctual/plank/commit/f1776a10b5766ced83256bbdcf1cc8ad700b7e56).
- **Recovery** · All three native apps share [ticket recovery](protocol/vision-sleep-resume.md).
  A surviving stream requests a fresh picture. A lost stream can resume
  for up to five minutes on a supporting Host. Test sleep, loss and expiry
  against both Host platforms. Also check explicit disconnect and takeover.
- **Window and toolbar** · Verify unequal Linux displays in one window, a
  single Mac display at 60 fps, saved width, **Move or Resize Window → Done**,
  **Show Bookmarks** and **FPS → Open in Window**. The system bar may be visible
  initially. Check keyboard, pen and mouse focus after dismissing controls.
- **Mouse speed** · The [slider](apps/apple-client/visionos-native/README.md#mouse-speed)
  applies to a raw mouse on the headset. The relay USB mouse uses its own
  movement without that multiplier. The 55 mouse checks and
  69 canvas checks passed. An isolated replay covered all 26 settings with
  Linux and Mac coordinate mapping. Absolute hover stayed unscaled.
  The actual Magic Mouse input path still needs a live headset check.
- **Network** · Check **Video → PLANK QUIC MTU** against the negotiated
  payload. Expect 1344 bytes on the tested automatic tunnel route. Repeat
  over direct Wi-Fi and with a manual limit. The interface MTU belongs in
  diagnostics.
- **Tablet** · See the [relay handoff](apps/avp-relay/HANDOFF.md) for the
  installed baseline, recovery checks and separate Dev and TestFlight
  registrations. Verify automatic attachment and the one-session Pen
  action. Keep Setup closed while drawing.

### Build and dependency follow-up

[Development builds](docs/development/build/github-builds.md#fast-development-builds)
run focused checks without installers. Use full Client jobs for the takeover
suite. Use the dedicated builder for Mac signing and pushed `main` for TestFlight. Contributor
signing branches and the PR comment build command are retired.

- [FFmpeg #44](https://github.com/instinctual/plank/pull/44#issuecomment-7635771861)
  remains deferred for a coordinated update of the Host and both Qt Clients.
- [NVENC headers #45](https://github.com/instinctual/plank/pull/45#issuecomment-7635774181)
  remains deferred for a newer qualified NVIDIA driver and matching API.
- [Transport qualification](https://github.com/instinctual/plank/actions/runs/49080426449)
  passed for the PR #48 comparison. The dedicated Mac timing test and
  standalone Vulkan qualification are separate from the package checks.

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
in `artifacts/packages/releases/1.7.5/macos/`. The comparison is stored in
`artifacts/packages/runs/49080423834/releases/1.7.5/macos/` and has SHA-256
`8d5425a99099047343dcff686f119494072c7294ad83712c1eff23cbb338df02`.

Use the same clip and settings for both runs. The timestamps record when
Quinn released its buffer references. Packing and discarding can both cause
a release. For a paired analysis, use a Client that exports the per-frame
[timing CSV](protocol/plank-transport/README.md#optional-packet-timing).
The standard native apps still use the ordinary receiver. The first internal-only
uploads predate PR #48. The external uploads include it.

## Shared build catalog

Use the [current package table](#current-desktop-packages) and the
[artifact guide](artifacts/README.md). Run `sha256sum -c SHA256SUMS` in
the version directory. Build numbers, signatures and source commits must
match the downloaded artifacts. The [1.7.5 catalog](https://github.com/instinctual/plank/blob/cdceab45fd195487f2cb8ba14de63df4b03554d3/HANDOFF.md#shared-build-catalog)
contains the prior checksums and build references.

<details>
<summary>External Git revisions for 1.7.14 through 1.9.2, including nested dependencies</summary>

```text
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

## Last signed Mac desktop packages

See the [published package catalog](#current-desktop-packages) for both
1.8.5 installers and the [1.8.4 build timings](#full-package-check-on-december-24)
for the previous comparison.
The older packages below remain available for comparison.

For the [PR #47](https://github.com/instinctual/plank/pull/47) playback comparison,
use the [signed Mac Host](https://github.com/instinctual/plank/actions/runs/49061915402/artifacts/16653589655)
from `43317411bf2b0f098c299442f184eafdde9f043f` on `main`. The
[signing run](https://github.com/instinctual/plank/actions/runs/49061915402)
used SDK 27.0 and Rust 1.99.1 with the 13 external revisions from the 1.7.8 catalog.
The 98 transport tests, encrypted loopbacks, package checks, notarization,
stapling and Gatekeeper passed. The downloaded arm64 executable targets
macOS 26.7 and contains the three new sender timing fields.

Both installers have the same name and version. The comparison PKG is
`artifacts/packages/runs/49061915402/releases/1.7.2/macos/plank-host_1.7.2_arm64.pkg`
(6,646,395 bytes, SHA-256 `1745b2c42922e0f4d791e3a4b4270005587789f70b3189d7a00c596150e957f4`).
The [rollback PKG](https://github.com/instinctual/plank/actions/runs/49022899542/artifacts/16638032006)
from `d0db48d1115314a2e4f3d00499f94a47c538a166` remains at
`artifacts/packages/releases/1.7.2/macos/plank-host_1.7.2_arm64.pkg`
(SHA-256 `1f8e3ace5230e3b7cbaa98ac322a3ac28dab14da67d10c88ab27a1d838dae2c8`).
No Host was updated.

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

- Run the [three 150 Mbps matrices](docs/development/build/release-build-runbook.md#native-transport-lifecycle-qualification)
  on the authorized development Mac using the verified 1.8.5 executable
  and the checked-in script. Keep the timing thresholds unchanged.
- On the release RPM and Ubuntu DEB, verify real sign-in, HEVC 10-bit
  playback, input, recovery under loss and extended playback. Confirm that
  an upgrade keeps the active settings and refreshes the factory template.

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


The [December 13 checkpoint](https://github.com/instinctual/plank/blob/cdceab45fd195487f2cb8ba14de63df4b03554d3/HANDOFF.md)
retains the earlier native builds, Dev acceptance results, transport
evidence and previous catalogs.
