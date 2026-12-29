# Repository Guidelines

## Mac Client compatibility scope

The Apple Silicon Host and Client each ship one installer for macOS 26.7 and
newer. Build both with SDK 27 or newer. Client bootstrap, the executable, and
the PKG use the 26.7 deployment target. Bundled dependencies must run on 26.7.
Use runtime availability checks for APIs introduced after 26.7. The Host
supports an explicit 27.0 override for candidate regression comparisons.
Chris (cnoellert) owns macOS 26.7 hardware and session validation; the operator
does not need a 26.7 test machine. This target is not experimental. Preserve
the macOS 27 build/regression gates and distinguish uninstalled build checks
from installed session acceptance. See `docs/development/plans/macos26-host-backport.md`.
Linux qualification rules are unchanged. Qualify the identical
Client package on both macOS 26.7 and macOS 27; compilation alone is not streaming,
audio, input or tablet acceptance.

## Native Apple clients

Share fixes and features across PLANK Vision, the iPad pilot and the native
Mac pilot by default. Check all three callers even when a report names one
device. Put common behavior, reusable SwiftUI views and regression tests in
`apps/apple-client/shared/`. Keep platform-specific presentation, OS APIs
and hardware integration in the relevant target. Verify shared changes on
all three build targets. All three use VideoToolbox hardware decoding.
Keep the native Mac pilot separate from the Qt macOS desktop Client.
For shared desktop UI changes, check both Ubuntu and macOS.

## Project Structure & Module Organization

This repository is in late integration and production hardening. It has a
packaged Host/Client vertical slice, but the remaining gates in
`docs/development/acceptance-criteria.md` still apply. This file defines repository policy
and supported product scope; `protocol/` and the focused architecture/security
documents define current subsystem contracts. Read `HANDOFF.md` after this file
for the exact current commits, artifacts, machine state, validation results,
and next test. The layout is:

- `apps/host/linux/` — RHEL/Rocky host, capture, encoding, authentication, and input helpers.
- `apps/host/macos/` — native macOS Host and platform integration.
- `apps/client/` — shared Linux/macOS client, decoding, presentation, and login UI.
- `apps/apple-client/` — PLANK Vision and the native Apple pilot sources, tests and pinned build recipe. See [the native build guide](docs/development/build/apple-native-builds.md).
- `apps/avp-relay/` — public Wacom accessory, Linux management and drawing services, and the headset Setup app.
- `protocol/` — shared schemas, feature negotiation, and test vectors.
- `packaging/<product>/<os>/` — platform installation metadata and integration.
- `tests/` — authentication, color, network, Wacom, and end-to-end suites.
- `docs/` — architecture, protocol, security, color-pipeline, and test-plan details.
- `probes/` and `scripts/` — standalone qualification binaries and report runners.

Keep host/client protocol changes synchronized. Preserve the upstream history and license notices of both forks.

The public AVP tablet accessory is part of the Client stack. Keep its code and drawing fixtures in this repository. Do not add private infrastructure
repositories as submodules or require their code or credentials to build.
Wake PC defaults off. Qt desktop Clients require administrator policy. The
three native Apple clients use the same opt-in control. Only an explicit
action on an offline saved workstation may contact the PLANK Relay wake
service. Keep magic packets and MAC addresses out of all Clients.
Keep Wake PC feedback consistent across the Qt and native Apple Clients.
Show the selected bookmark while sending. A relay acknowledgement starts a
five-second confirmation. Only the normal status check can report the Host
online. Status updates must leave the original timer running. Keep errors
visible until dismissed. Test with a loopback relay and simulated bookmarks.

Keep desktop connectivity checks informational and limited to the visible
launcher. One reply satisfies the Internet check. VPN requires all configured
targets to reply in the same round. Report a partial count when only some
respond. Resolve names afresh with IPv4 and keep site targets out of public
defaults, tests and documentation. Exercise the shared Qt launcher and the
live dialogs on both desktop platforms.

Linux Host and desktop Client source is tracked directly at `apps/host/linux` and
`apps/client`. Commit product changes and integration updates together here.
Only the Linux Host needs the external Git dependencies in `.gitmodules`.
Use saved bookmarks for workstations and check their status directly.
Keep Bonjour discovery for tablet and Pencil relays.
Preserve the old component checkouts and their public refs for
historical releases and contributor test branches. Start the consolidated revision
in a fresh worktree when the old submodule working directories are populated.
Scripts are grouped under `scripts/build`, `scripts/package`, `scripts/test`
and `scripts/maintenance`; consult `docs/README.md` for documentation routing.
Keep private deployment notes outside Git. HANDOFF contains current state and
remaining gates, not an accumulating session transcript.

Treat tracked files and commit messages as public-facing. Keep passwords in a
password manager/OS Keychain and private deployment notes in
`~/.local/share/plank/private-notes/` (directory `0700`, files `0600`). Private
audits belong alongside it in `private-audit/`, never inside an ignored checkout
directory. Read the private notes' local README before machine-specific work;
do not copy account names, addresses, credentials or private captures back into
Git. Public documentation uses role names, environment-driven paths and reserved
examples. See `docs/security/private-information.md` for hook setup, CI scope,
private denylist handling and publication limitations. Never print secret matches
in tool output, reports, commit messages or CI logs.

The Linux product input scope is keyboard, absolute-position mouse with buttons
and scrolling, normalized pen-tablet fallback, and raw-HID Wacom forwarding.
Do not restore gamepad/controller support, direct generic-touchscreen
forwarding, touchscreen-as-trackpad emulation, or a relative/absolute mouse
mode preference. Physical Wacom touch interfaces remain part of raw-HID Wacom
device forwarding and are distinct from generic direct-touchscreen input.

The operator also authorized qualified Tangent panel forwarding between Ubuntu
Clients and Rocky Hosts. Keep it separate from Wacom, bound it to authenticated
session ownership, and preserve ownership until disconnect rather than following
window focus. The allowed devices are the Element Mf (including KnobX1), Tk, Kb and Bt under
their four measured USB IDs and shared HID descriptor. Track installed controls
and panel feedback separately from descriptor verification. Do not enable generic USB
forwarding, firmware-programming commands or a public USB/IP listener. The
Rocky Host RPM installs independently of ELRepo and `kmod-usbip`. Keep the
driver out of RPM dependencies that DNF installs automatically. Provision a
compatible ELRepo driver explicitly on workstations that forward panels, and
keep kernel changes under workstation policy. The Host tries to load the
optional controller before startup and advertises it when available.
Include the [Rocky Host installation steps](docs/releases/template.md#install-or-upgrade-the-rocky-linux-9-host)
in every GitHub release from 1.5.03 onward.

UPnP/NAT traversal is not a PLANK capability. Do not restore the
removed miniupnpc dependency, automatic gateway port mappings, IPv6 pinholes,
or UPnP configuration and command-line toggles. Routing and firewall policy
remain administrator-managed.

ENet and the inherited GameStream transport are not current build inputs.
The Host and Client consume shared wire constants and structures from
`protocol/plank-transport/include`. The desktop streaming implementation and
`plank_client_stream.h` live in `apps/client/streaming-core`. Kymux is tracked
source in the parent. Linux virtual input and the media build recipes are
tracked source in the Linux Host. Do not restore ENet,
nanors, retired transport source or their build wiring. Historical builds are
not supported; preserving attribution/history does not require unused code in
the current checkout.

Selecting Native X11 in a Client bookmark defaults to H.265 NVENC 10-bit
4:4:4 identity. Linux desktop video encoding is NVENC only. Stored profile IDs remain stable.
The Qt desktop Clients choose a decoder internally. Test exact-format
hardware decoding first. H.264 may fall back to the FFmpeg software path for the
same selected bookmark profile; HEVC requires hardware decoding and must fail
clearly if the exact hardware path cannot initialize. Apply this by codec,
not by Host encoder backend. A hardware path is acceptable only after a
real profile-specific test frame proves the requested codec profile, bit depth,
chroma sampling, range, and identity mapping. On the qualified Intel NUC, HEVC
Rext 10-bit 4:4:4 identity is hardware-decoded through VA-API to a Y410 surface
and presented through the EGL Y410/XR30 identity path. H.264 NVENC 8-bit 4:4:4 can use the exact-format FFmpeg software decoder
when the Client GPU lacks that H.264 profile. Never silently substitute H.264 High 8 4:4:4, 4:2:0,
another codec, or any other profile. If neither exact hardware nor exact
software decoding works for an eligible H.264 profile, fail the connection clearly.

Intel NUC Gen11 (Tiger Lake) is not qualified Client hardware. The operator
excluded it after repeated video-engine GPU hangs in full sessions; isolated
decode and GPU-sampling checks passed, so the underlying cause remains unresolved.
Do not use Gen11 for release acceptance or resume that investigation without
operator direction. This is a hardware qualification policy, not a runtime
generation blacklist. See `docs/hardware/intel-nuc-client-qualification.md`.

## Product versions and Vision delivery

Use [packaging/VERSION](packaging/VERSION) for both desktop Hosts and Clients,
PLANK Vision, the native Mac and iPad pilots, Relay Setup and both Linux relay
packages. When preparing the first installable candidate for a new feature,
advance the shared patch number without waiting for a separate request.
Use an explicitly requested version instead when provided. Keep that version
for retries, the other products and the coordinated release of the same work.
Commit the version and user-facing changelog before starting the builds.
The relay builder renders its Debian changelog in the build snapshot.
Keep Apple build numbers, package revisions and protocol versions independent.
Multiple TestFlight builds may share a product version.

For a GitHub release, update [CHANGELOG.txt](CHANGELOG.txt) before tagging.
Use the exact version, Pacific release date and short, plain-text Client and
Host summaries. Omit empty sections. Keep candidates, individual TestFlight
uploads and rollback checkpoints out of this history. Run
`python3 scripts/test/check-release-changelog.py` and follow the
[release steps](docs/development/build/release-build-runbook.md#release-recording)
to include and verify the text file with the downloads. The desktop Client
still uses `apps/client/app/res/changelog.md` for its offline version dialog.

For trusted Apple iteration, use the [local development commands](docs/development/build/local-apple.md#development-builds).
They use `dev-local` and do not produce distribution packages. Run local
unsigned checks with `--verify` or retain a numbered inspection archive
with `--archive`. See the [native build guide](docs/development/build/apple-native-builds.md).
Use the protected manual GitHub workflow for authorized TestFlight delivery. Vision delivery requires the headset archive and
shared tests. Keep Mac and iPad pilot builds out of that dependency chain.
Use `scope=vision` with `testflight=false` to exercise it without uploading.
Standard native Client builds skip both simulators. Request
`scope=simulator` for Vision alone or `scope=full` for both simulators
alongside the device builds. Verify headset behavior on the device.

Dispatch an authorized TestFlight delivery from the exact pushed `main` commit.
Default to internal-only TestFlight. Enable external eligibility only for
the requested headset apps (Vision, Relay Setup or both). Confirm the exact
group, export scope and Apple review state separately. Report availability
only after checking group membership and the corresponding testing state.
Relay Setup has its own delivery workflow.
Keep unsigned device archives, their matching debug symbols and provenance
under `artifacts/qualification/`. Verify the source, build number, executable
hash and bundle metadata before recording them. An archive does not prove
TestFlight availability.
Collect the native Mac pilot ZIP alongside the other packages with
`scripts/package/collect-package.py` and product `native-macos`. Preserve
its build number and distinguish it from the signed desktop Client PKG.

## Build, Test, and Development Commands

Use the local builders for trusted iteration without waiting on GitHub
Actions. GitHub hosts source, pull requests and published releases.
Start checks manually. Do not install timers or schedule builds or dependency
scans. Run `python3 scripts/maintenance/check-dependencies.py` only on
operator request. Review external PRs first and only run isolated hosted
checks when requested. Keep manual hosted release checks and delivery
controls until their replacements pass equivalent validation. Never grant a signing account
unattended root access to execute code from a checkout.

Run `scripts/ci/block-external-plank-fetches.sh` only on disposable workers.
It changes the current user's global Git URL rules.

macOS Host builds use **SDK 27 or newer** and a **26.7 deployment target** for
one package covering 26.7 and newer. Hosted compilation and component regression
tests continue on macOS27. Qualify the identical signed package on 26.7 and 27
before treating the shared package as accepted; use the validation ownership
above. No broader older-OS support is implied. Reference Macs are read-only
unless the operator explicitly reassigns one for development. Use only the
currently authorized test Mac; private notes hold the current assignment and
session-preservation constraints. Build unsigned probes on hosted SDK27 workers.
Use the dedicated Apple builder for the signed fullscreen diagnostic. Run
probes on the test Mac only within the operator's authorization.
Beta results require revalidation against the final
OS release. This work does not change the supported Linux release gates below.

Keep the hosted `macos-client` job for unsigned desktop Client checks.
Use the [dedicated Apple builder](docs/development/build/local-apple.md)
for trusted development builds and signed desktop packages. Reserve the
authorized development Mac for installed checks and approved experiments.
See the [Mac Client runbook](docs/development/build/macos-client-build-runbook.md).
Do not compile Linux packages on the Mac or restore inherited prebuilts.

Builder and hardware-test roles are deliberately separate:

The Ubuntu Client uses the Qt session frontend and direct PipeWire playback
under the ordinary `plank-client` identity. Build and test it with the dedicated
Linux Builder. The Client package build runs the component, sanitizer,
compositor, launcher and package-upgrade checks before collecting the DEB.
There is no separate Qt product or experimental configuration namespace.
Preserve existing bookmarks, Host trust, administrator policy and log paths.
The macOS desktop Client uses Qt with Metal presentation and native Core Audio
for playback and microphone capture. Keep platform-specific rendering and audio
backends separate while sharing the Qt session controls. Installed Mac session
acceptance and remaining parity work are still required before release; see
`docs/development/plans/macos-qt-session.plan`.
Do not ask the operator to repair VM prerequisites or distribute a standalone
probe as the Client.
Hosted tests do not replace exact-candidate hardware/session acceptance. Read
HANDOFF and the private notes for current test-target availability and results.

Mac transport performance qualification runs on the authorized development Mac,
using the exact GitHub-built test executable with the Host's shipping features.
The operator moved the unchanged 150 Mbps/three-matrix timing gate there after
hosted workers failed it with both the accepted baseline and candidate. Keep
hosted functional checks and all loss/latency thresholds unchanged. Run the
full package checks on the signing Mac. See the release runbook's native
transport qualification section.

Use the [dedicated Linux Builder](docs/development/build/local-linux.md) for
trusted Linux Host, Ubuntu Client and both Linux relay builds. Use
`scripts/build/local-linux.sh client dev` or `host dev` for fast edits.
For packages use `scripts/build/local-linux.sh PRODUCT candidate` on a
clean feature branch or `release` on clean, pushed `main`. Products are
`host`, `client`, `relay-amd64` and `relay-arm64`.
Keep compilation and caches local to that VM. Use the shared checkout for
editing and collecting packages. Use `client candidate --quick` only for
a local Ubuntu testing package. Collect it in the normal version and branch
folder alongside the full candidates. Preserve each package’s
`validation.level` and the quick DEB’s adjacent receipt. Run full checks
before distribution. Keep requested external PR checks,
privileged Mac Host tests, Apple delivery and fallback runs on
[GitHub-hosted workers](docs/development/build/github-builds.md).
The Rocky Linux 9.7 container builds the Host RPM. Ubuntu 26.04
builds the Client DEB with Qt 6.10.2 and the pinned private FFmpeg 9.0.3 tree.
Apple Silicon runners use macOS 27 and SDK 27 or newer. Public pull requests
must not receive signing or deployment credentials or run on internal machines.

Pushes, PRs and version edits do not start GitHub jobs. For a clean
reviewed commit use `python3 scripts/build/local-checks.py plan` and
choose `policy`, `changed` or `full` as needed. See the
[local checks](docs/development/build/release-build-runbook.md#local-checks).
Check existing runs before a manual hosted dispatch. A build request alone
does not authorize deployment, GitHub publication or TestFlight delivery.

For every requested macOS desktop Host or Client candidate, deliver a
signed, notarized and stapled PKG by default. Include both Mac products in
a full candidate set. Follow [Signed Mac installers](docs/development/build/local-apple.md#signed-mac-installers)
from a clean, trusted checkout of the reviewed commit. Use
`scripts/build/local-apple.sh both --sign` for the pair. Once the owner
opts in, the restricted SSH key can request unattended signing through
a one-shot launchd job in the logged-in Mac build user's graphical session.
Keep signing identities and credentials in the private Keychain and the
owner's configuration outside Git. Local signing must run without sudo,
per-build approval or password prompts.

Before releasing a Mac Host, verify that the full unsigned hosted Host
job passed at the exact source SHA and deployment target. It must cover
the privileged installer filesystem fixture, cross-user HTTPS handoff and
its negative control. All other build, test and package checks remain
mandatory on the dedicated Mac. Verify and collect each installer in the
local catalog. Pull request and development checks stay unsigned.
Rebuild releases from the same pushed `main` commit. Native pilots and
TestFlight follow their own delivery instructions.

For a timed full build, record wall time, per-product durations, failed
attempts, source commits, verified dependency reuse and compiler-cache
hits and misses. Separate hosted queue time from execution. Keep raw logs
private. Verify the catalog checksums and distinguish a mixed-revision
test set from packages qualified together for release.

In the Mac Host disconnect fixture, wait for the synthetic provider's
`macos_display_released` event before comparing authenticated snapshots.
Receiver exit alone does not establish display restoration. Keep the
three-second bound, both restored dimensions and the repeated read check.

Use Python 3.11 or newer for the repository CI tests, which use
`hashlib.file_digest`. The native Apple build scripts require Python 3.12+.
Run `python3 scripts/test/check-repository-layout.py` after documentation
changes. Keep the public README focused on installation and everyday use.
Put verified builds, checksums and remaining tests in `HANDOFF.md`.

- Install Host candidates and run NVIDIA/display/input hardware qualification
  on the authorized hardware test Host; do not compile release packages there.
- Install Client candidates and run interactive video/audio/input/Wacom tests
  on the authorized Development NUC; do not compile release
  packages there.
- End-User NUCs are clean manual-install/test targets. Do not build there or
  remotely install packages unless the user explicitly authorizes it.

The Linux Builder and dedicated Mac are build-only appliances. Do not install an ordinary
candidate RPM or DEB on its builder. Validate uninstalled package contents,
dependency closure, version, hashes, private runtime paths, and
service/autostart absence there. Install the exact transferred package on the
corresponding hardware test target and verify its installed version and binary
hash before functional acceptance. The Client is interactive and must not
ship, enable, or start a systemd user service or any other autostart entry.

Read `docs/development/build/release-build-runbook.md` before every candidate package build. It
is the canonical command sequence and failure-signature reference. In
particular, Qt client validation over headless SSH must use
`QT_QPA_PLATFORM=offscreen`; a display-plugin abort from an ad hoc invocation
is not a compiler or packaging failure.

Read the [Linux bootstrap guide](docs/development/build/builder-vm-bootstrap.md)
or the [Apple provisioning guide](docs/development/build/local-apple.md#provisioning-a-replacement-mac)
before preparing or replacing the corresponding machine. Builder paths come
from its documented `PLANK_*` path contract and
must not be inferred from an old session or hardcoded for a new VM. Recreate
the canonical Git clone, Rust/Cargo cache, Client FFmpeg, Host FFmpeg, Boost,
local submodule sources, and qualification SDK input from pinned sources; do
not copy old prepared trees. The dedicated VM hosts the two isolated Linux package environments. The hardware test Host and Development NUC are installation and
hardware-test targets, not fallback build machines.

For Native10 component experiments, use the hosted `linux-native10-tests` job
before a full Host candidate build. It runs exact production-header fixtures
and exports hardware probes without the full media dependencies. It does not
replace package or installed-stream acceptance. The Linux Host compiler-output
cache is separate from prepared dependencies: preserve clean source/build trees,
per-object compiler/header/flag validation, fresh linking/tests, trusted-success
cache saves and the full CUDA architecture set. Do not reuse candidate build
trees or cached installers. See the build runbook for qualification status.

Use clean Git source snapshots for packages. Only local development builds may reuse their own generated projects. Reuse the prepared, Git-ignored
host and client FFmpeg trees; creating a worktree does not recreate those build
inputs. Desktop Clients no longer build, link or package SDL/SDL_ttf. Linux
uses direct PipeWire, macOS uses native Core Audio, and both share Qt session
controls with platform-specific GPU presentation. Require the no-SDL source
and packaged-linkage gates; do not restore the retired session/audio backends.
Every product dependency patch is a required, reproducible build
input. A dependency bootstrap must either apply each selected patch or prove
that the exact patch is already applied; a source/patch mismatch must stop the
build. The package preflight must independently verify the patched prepared
source. The Linux runner uses its local Git mirror and seeds the Host's
external dependencies from pinned local copies. The Apple dispatcher sends
missing commits in a SHA-256-verified Git bundle. Set `PLANK_BUILD_BRANCH`
explicitly in detached package worktrees. Use `main` for a release or
the lowercase kebab-case branch name for a candidate. Desktop candidates
include the branch in the package identity and visible version. Relay DEBs
keep numeric versions with the branch recorded in the catalog.
Do not use `pgrep -f` loops as completion watchers because they
can match themselves. Do not fall back to archive-based source snapshots.
Retain exact root and recursive-submodule commit provenance in `HANDOFF.md`.

Keep the Linux Client builder minimal after an accepted candidate is copied to
`artifacts/packages/` and all commits are pushed. Retain only the canonical
clone and prepared dependency/cache paths named by its `PLANK_*` manifest.
The local runner replaces its own per-product package scratch directory.
Retain the managed development build trees, toolchains and caches. Remove
obsolete transfer bundles and loose diagnostics after verification. Runtime settings and persistent logs belong on the
hardware-test targets and are not build inputs.

A Rocky-only candidate initializes the external sources under `apps/host/linux`.
Use one clean PLANK worktree and link the canonical prepared Host FFmpeg directory
into its Git-ignored path. The [release runbook](docs/development/build/release-build-runbook.md)
gives the exact commands.

Use a Host-builder-local build directory under `$PLANK_WORK_ROOT`. Host
packaging defaults to eight build jobs; override it only with a positive
`PLANK_BUILD_JOBS` value after
considering local CPU, memory, and storage behavior. Pass the retained exact
Boost 1.92.0 source through `PLANK_BOOST_SOURCE_DIR` as documented in
the release build runbook; a clean candidate must not download Boost again.
Keep final packages in the version/platform catalog under `artifacts/packages/`.
Use `scripts/package/collect-package.py` (called by package builders) to retain
checksums and source provenance. Never write flat copies or relabel an existing
candidate after merging; rebuild from main instead. See `artifacts/README.md`.

The Host RPM must install and own `/var/log/plank`
as `root:root` mode `0700` before services start. systemd 252 opens `append:`
log output before creating `LogsDirectory=`, so that directive alone cannot
bootstrap a fresh installation. Require the finished-RPM directory gate and
an installation test with the log directory absent when changing this path.

The host has one administrator-owned INI configuration file at
`/etc/plank/host.conf`; do not restore `host.env`, shell
continuations, or a second configuration source. Keep mutable workstation
identity in `/var/lib/plank/plank-state.json`, separate from
configuration and TLS material. There are no deployed legacy installations,
so do not add old Sunshine configuration/state migration or compatibility
paths unless the user explicitly changes that product rule.

The host PAM service is `/etc/pam.d/plank-host`. The broker reads
`security.allow_root_login` from `host.conf`, defaults it to `false`,
and otherwise delegates account authorization to the host's PAM/SSSD policy,
including FreeIPA HBAC; do not restore an application-specific user allowlist.
Enabling root does not bypass active-desktop ownership. The root supervisor is
the only PAM-broker connector; the media worker receives a connected descriptor
over a private inherited channel and exchanges credentials directly with PAM.
Do not add a direct-connect fallback or forward passwords through the supervisor. Keep the
broker directory/socket and TLS private key `root:root` with modes `0700`/`0600`
and do not restore a service-access system group or sysusers entry.

Run the current Host hardware qualification from a complete clean checkout at
the exact package root commit on the hardware test Host, not on the GPU-less builder:

```bash
qualification_build=${PLANK_BUILD_DIR:-"${PLANK_WORK_ROOT:-${XDG_CACHE_HOME:-${HOME}/.cache}/plank-build/work}/qualification"}
cmake -S . -B "$qualification_build" -DCMAKE_BUILD_TYPE=RelWithDebInfo
cmake --build "$qualification_build" --parallel
ctest --test-dir "$qualification_build" --output-on-failure
./scripts/test/run-host-qualification.sh
```

The report runner verifies NvFBC X11-to-CUDA capture without changing Xorg,
inventories KMS, and performs a real 2160p60 NVENC HEVC Rext 10-bit 4:4:4
encode. NvFBC 1.9 is an 8-bit source path and must be labeled
`8-bit-source/up-converted`; native 10-bit capture is not a gate for this
baseline. Treat hardware qualification results as gates for the affected path,
and record incomplete or unavailable hardware checks honestly.

## Coding Style & Naming Conventions

Follow the established style and formatter of the upstream Sunshine or Moonlight-Qt subtree being changed. Keep C/C++ names descriptive and preserve surrounding conventions. Use lowercase kebab-case for documentation (for example, `color-pipeline.md`) and group tests by subsystem. Avoid broad privilege: isolate PAM, DRM/KMS, and input-device operations in narrowly scoped helpers.

## Testing Guidelines

Every protocol change requires host and client tests, updated version/feature negotiation, and compatible test vectors. Add focused tests under the matching `tests/<subsystem>/` directory. Validate security failures as well as success paths. Hardware-sensitive work must exercise `docs/development/acceptance-criteria.md`, including packet loss, 10-bit pixel checks, session cleanup, and real Wacom events.

## Commit & Pull Request Guidelines

Before deleting a merged or superseded branch, check its contributor-testing
role, any workflow approval registry and live signing-environment policies. A branch
can remain operationally required after its code reaches main. Retain approved
contributor test branches until the operator explicitly retires that workflow;
merge ancestry or patch equivalence alone is not sufficient for deletion.

The integrated products retain their upstream histories. Follow the established short, imperative subjects with an optional subsystem prefix,
such as `protocol: negotiate source bit depth`. Keep commits focused. Product and protocol changes can share one commit.
Retain upstream commit references when cherry-picking. Pull requests should
describe affected host/client behavior, security implications, target hardware
tested, commands or procedures run, and any known fallback. Include screenshots
for UI changes and link the relevant plan phase or issue.
