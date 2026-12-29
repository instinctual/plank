# PLANK Release Build Runbook

Run trusted builds on the [Linux Builder](local-linux.md) and the
[dedicated Mac](local-apple.md). Use Python 3.11+ for repository checks and
Python 3.12+ for native Apple tooling. The Linux toolchain details below
describe the environments inside the Builder's disposable containers.

[GitHub-hosted jobs](github-builds.md) require manual dispatch. A push,
pull request or `packaging/VERSION` edit starts no build. Review external
pull requests without building unless a build is requested. Keep all
outside code off internal builders. Use isolated hosted workers for any
requested external checks.

## Builder and test responsibilities

Before provisioning, follow the [Linux bootstrap](builder-vm-bootstrap.md)
or [Mac setup](local-apple.md#provisioning-a-replacement-mac) guide.
Use the builder's current `PLANK_*` manifest. Recreate tools and dependency
trees from pinned inputs on a replacement builder. Resolve prerequisites
on the builder. A standalone probe cannot substitute for a packaged Client.

Use clean Git checkouts for packages. Reserve generated project reuse for
local development. Apply every [required patch](dependency-patch-inventory.md)
or prove it is already applied. Fail on mismatch and independently verify
the prepared sources during package preflight. For detached worktrees set
`PLANK_BUILD_BRANCH` explicitly. Desktop candidates display the branch.
Relay DEBs retain numeric versions and record the branch in the catalog.

Check package contents, dependencies, versions, hashes and runtime paths
before transfer. Check that Clients ship no service or autostart entry.
On authorized hardware, match the installed version and binary hash to
the package before functional testing. Use the hardware test Host for
NVIDIA, display and input checks, the Development NUC for Client sessions
and the assigned development Mac for Mac sessions. Build unsigned Mac
probes on hosted SDK 27 workers and the signed fullscreen diagnostic on
the dedicated Apple builder. Run probes only within the operator's approval.

For timed builds record total and per-product durations, failed attempts,
commit IDs, dependency reuse and compiler cache hits and misses. Separate
hosted queue time from execution. Identify mixed-revision results. Watch
the actual job or process ID. A `pgrep -f` loop can match itself. Keep raw
logs private.

On the Linux Client builder, remove obsolete transfer bundles and loose
diagnostics only after collecting the accepted candidate and pushing all
commits. Retain managed development trees, toolchains, the canonical clone
and verified caches.

## Local checks

Start from a clean, reviewed checkout on the Linux Builder. Choose a mode
according to the evidence needed.

| Command | Scope |
| --- | --- |
| `python3 scripts/build/local-checks.py plan` | Show the revision range and selected checks without running them. |
| `python3 scripts/build/local-checks.py policy` | Check privacy, repository layout, CI tests and package collection. |
| `python3 scripts/build/local-checks.py changed` | Run policy followed by affected development builds, relay verification and standalone checks as selected. |
| `python3 scripts/build/local-checks.py full` | Run policy and the full local Linux and unsigned Apple verification suites. |

The default comparison uses the merge base with local `main` or the previous
commit when `main` is absent or already at HEAD. Pass `--base REVISION` to
check a different range. The two builders can run concurrently. Each runs
one product at a time. Keep other workloads off the machine during timing
qualification. For in-progress edits use the product's development command.
Run [dependency monitoring](../dependency-maintenance.md) separately.

Linux `verify` builds and checks packages in scratch space. It leaves the
distribution catalog unchanged. For full unsigned desktop checks run
`scripts/build/local-apple.sh host --verify` or
`scripts/build/local-apple.sh client --verify`. Use the
[native Apple commands](apple-native-builds.md#ordinary-builds) for the
device archives and native Mac pilot. These checks leave signing, uploads,
publication and installation to separate authorized steps.

## Preparing installers

Use the normal candidate commands on a clean, reviewed feature branch.
For both desktop Mac installers run `scripts/build/local-apple.sh both --sign`.
Build releases afresh from the same pushed `main` commit on both builders.
Confirm the full regression results and package manifests for that commit.
Follow the [signing procedure](#local-mac-signing), including the three
privileged Mac Host checks on the exact release SHA and deployment target.
Keep installed hardware acceptance separate. Installation,
[TestFlight delivery](apple-native-builds.md#testflight) and GitHub publication
each require a separate request.

Before requesting a hosted fallback or release check, look for an applicable
successful run on the exact source SHA. [Focused hosted checks](github-builds.md#fast-development-builds)
require explicit `--development` dispatch and produce no installer.

Hosted jobs reuse exact-input dependencies and separately validated
compiler-output caches. Never reuse build trees, packages or signing state.
Pass `--clean-bootstrap` after the product in `scripts/ci/dispatch.sh` to
skip both cache restore and save for a fresh hosted bootstrap.

A full application rebuild still permits reuse of verified, exact-input
dependencies. Reserve `--clean-bootstrap` for an explicit dependency-bootstrap
qualification, not ordinary rebuilds after a merge. All four hosted products
have exact-input dependency caches. Linux Host retains prepared FFmpeg and
Boost sources, Ubuntu Client retains patched FFmpeg, and macOS Client retains
prepared libraries and Qt. The other three products also retain the pinned
Rust toolchain and downloaded Cargo inputs; macOS Host uses native Apple media
frameworks, so has no separate FFmpeg/Qt dependency build to cache. The two Linux
products may reuse compiler results, but tests, linking and packaging always
run afresh. Signed Mac builds compile fresh application and transport objects. See
`github-builds.md` for cache boundaries and cold/warm qualification status.

For Native10 optimization experiments, first dispatch
`bash scripts/ci/dispatch.sh linux-native10-tests`. This small Rocky job
runs normal/sanitized production-header and version-policy fixtures and exports
hardware probes without preparing full Host dependencies or making an RPM.
Run `scripts/build/local-linux.sh host candidate` for complete candidate qualification.
The component job does not replace full package, transport or installed-session gates.

Dependency fingerprints use the actual recipes, patches, source content and
compiler/SDK/library identities. Documentation commits, unrelated installed
utilities and runner-image rollout dates are excluded. Download-only Rust/Cargo/
Boost inputs are relocatable; compiled libraries retain exact build paths and
OS/deployment contracts. Changes to cache eligibility require an explicit schema
revision; ordinary orchestration fixes must not invalidate all dependencies.
The Linux FFmpeg groups use fingerprint schema 4. Other desktop groups
remain on schema 3. Only changed keys need initial population.

Before opening a new build branch, check cache visibility as well as dependency
inputs. A manually dispatched Actions run can restore from its own branch or
the default branch, not another feature branch even when it is an ancestor and
has identical dependency keys. `gh cache list --ref refs/heads/<branch>` lists
that branch's entries. Do not promise reuse merely because a previous feature
branch built successfully. Keep approved dependency updates and their populated
caches on `main` so subsequent branches can inherit them. Do not merge
unaccepted product changes solely to warm a cache. If isolated work needs an
unmerged dependency baseline, account for this one-time cold build; subsequent
dispatches on that branch reuse its verified caches. Do not request
`--clean-bootstrap` for a bookmark/UI change or restart a running bootstrap
without a failure that justifies it.

This is the canonical, repeatable procedure for producing PLANK host
and client candidate packages. Read it before changing or running a release
build. `AGENTS.md` defines machine policy; this runbook supplies the exact
sequence and records known failure signatures.

For a clean replacement builder, read `docs/development/build/builder-vm-bootstrap.md` first.
It recreates every non-Git input and defines the path-variable contract.
Absolute paths in historical release records are provenance, not reusable
configuration. Export `PLANK_SOURCE_ROOT`, `PLANK_CANONICAL_ROOT`, `PLANK_WORK_ROOT`,
`PLANK_DEP_ROOT`, `PLANK_PACKAGE_ROOT`, `PLANK_RUSTUP_ROOT`, and
`PLANK_CARGO_ROOT` for the current builder before using the commands below.

## Package catalog and source layout

Desktop Clients use Qt session controls with Linux PipeWire or macOS Core Audio.
SDL/SDL_ttf are no longer build inputs. Source and package gates reject their
APIs/linkage. The Linux private runtime contains the qualified FFmpeg libraries;
Mac packages retain Qt, FFmpeg, OpenSSL and Opus. Never reuse an old prepared
Mac dependency prefix after this removal: rebuild it through the pinned bootstrap.
Desktop Clients link libavcodec, libavutil and libswresample, with no libswscale
application dependency. The retired SDL software renderer was its last consumer;
do not force unused libswscale linkage or shipping to satisfy an old gate. Qt
scales decoded planes on the GPU and has separate importer/color qualification
gates. Prepared FFmpeg trees still include libswscale for their own command-line
tools and filters; those development files are not Client runtime requirements.

Products live under `apps/`; packaging templates under `packaging/<product>/<os>`.
All product source is in this checkout. Root `.gitmodules` records external
dependencies at their actual product paths.

The package scripts assemble into the explicit candidate scratch directory,
run their existing package gates, then call `scripts/package/collect-package.py`.
The collector writes to `$PLANK_CANONICAL_ROOT/artifacts/packages` by default
(override with `PLANK_ARTIFACT_ROOT`). Main builds use
`releases/<version>/<os>`; feature builds use `candidates/<version>-<branch>/<os>`.
Filenames retain product and architecture. Each version contains a manifest
and checksums. Keep this catalog outside disposable candidate worktrees.

When bringing a package back from another builder, run the collector locally
with the exact source commit, branch, product, OS, architecture, target OS and
the builder's independently recorded SHA-256 (`--expected-sha256`). For a
checked candidate, pass `--validation passed` and copy `--validation-level`
from that installer’s record. Preserve the original check scope during
transfer. Never relabel a feature package after merging. See `artifacts/README.md`.

Root CMake only builds qualification tools/tests. To validate repository
structure and package collection without Linux hardware dependencies, use
`-DPLANK_BUILD_LINUX_QUALIFICATION=OFF`. This is not a product build or hardware
qualification substitute.

## Distribution build paths

Product build entrypoints source `scripts/build/build-paths.sh`. Preserve its
C/C++ file-prefix maps and Rust remap flags, including the macOS SDK27
`strip=none` workaround. Do not set `CARGO_ENCODED_RUSTFLAGS`: it overrides
the required Rust flags and is rejected. Build roots must not contain whitespace,
quotes or equals signs. These mappings affect diagnostic/debug filenames, not
filesystem access, media configuration or protocol behavior.
Cargo native objects use `HOST_*FLAGS`/`TARGET_*FLAGS`. Do not export plain
`CFLAGS`/`CXXFLAGS` through qmake/Make: Make exports its replacement app flags
to Cargo, which can inject the ARM C-only forced header into Ring assembly.

Client FFmpeg bootstrap sanitizes only the generated `FFMPEG_CONFIGURATION`
diagnostic string after configure, retaining all codec/platform options and the
identity-GBR patch. Its actual install prefix and pkg-config metadata remain the
prepared dependency directory. Rebuild old prepared Client libraries with the
current bootstrap scripts; stripping or relabeling an old library is not enough.

HEVC identity-GBR aliases must be inside FFmpeg's `get_format()` hardware
selection function. FFmpeg 9 also has an alpha-format switch with similar
context: a patch applying cleanly there does not enable hardware decoding.
Bootstrap and preflight check the actual function. Both Client build gates
also decode the real 8/10-bit identity fixtures and require the platform
hardware format to be offered before selecting software for the test. These
GPU-free checks catch a broken patch or mismatched library; they do not replace
installed exact-profile hardware decoding, color or sustained playback tests.
The Mac bootstrap also applies the pinned VideoToolbox HEVC hardware-required
patch: a CVPixelBuffer alone is not proof of a hardware decoder. Preflight checks
that patch and its resulting source before building/signing the Client.

macOS OpenSSL is configured for a neutral product prefix and staged with
`DESTDIR`. Only development pkg-config/link metadata is relocated into the
prepared tree. Its runtime configuration default is `/etc/plank/openssl`,
not a builder's home directory; no configuration, optional provider module,
engine, or trust-policy file is newly shipped. Bundled dylibs are relocated and
signed by the existing app packaging step. Never modify signed release bytes.
OpenSSL links with `-headerpad_max_install_names` so staged development install
names can grow without exceeding Mach-O load-command space.

All four package entrypoints run `check-package-build-paths.py` on their payload
before collecting a package (the RPM is extracted after normal debug stripping).
It rejects embedded Linux/macOS home paths
and reports counts only. Run `tests/packaging/test-build-paths.py` when changing
this policy. This narrow reproducibility gate supplements, not replaces, the
private denylist/history/asset audit and live runtime acceptance.
Client DEB and Mac assembly remove debug sections before hashing/signing; the
unstripped development binary remains available privately. This also removes
assembly DWARF from static dependencies, which compiler file macros do not map.
DEB BUILD-INFO records both unstripped-build and actual packaged binary hashes.
The pinned official macOS Qt6.10.2 libraries contain three public vendor source
paths (six occurrences). The gate allows only those exact NUL-terminated strings
inside their specific QtQuick/QtWidgets frameworks, never a general vendor or
home-directory exemption. They are not operator metadata; do not rebuild Qt or
edit its runtime strings solely to remove public upstream diagnostics.

## Rocky Host shows Offline after a configuration change

A running `plank-host.service` confirms that the supervisor is alive. Its worker opens
the HTTPS discovery port. If the port refuses connections and the supervisor reports
`Unable to fork PLANK worker: Connection reset by peer`, check the preceding worker
message in `/var/log/plank/host-supervisor.log`.

A read-only filesystem error creating `/etc/plank/credentials/` means the worker fell
back to a relative TLS path while reading `/etc/plank/host.conf`. Compare the active
file with the matching RPM's template. Check `cert`, `pkey` and `file_state` under
`[security]`, and `log_path` under `[logging]`. Restore missing entries while keeping
the site's overrides and the existing machine certificate, key and state. The
supervisor retries the worker automatically. Verify that `/serverinfo` answers on the
configured port and lists the expected capture sources.

The RPM marks `host.conf` as `%config(noreplace)`. An upgrade can leave a customized
file active and place the packaged template in `host.conf.rpmnew`. A leftover
`.rpmnew` can be from an older package. From 1.8.5, use the
[packaged factory copy](../../../packaging/README.md#host-rpm) at
`/usr/share/plank/host.conf.default` when provisioning from scratch.
Never delete the active file before invoking DNF. A same-version install
can succeed without writing any files. Verify the finished RPM contains
the [source template](../../../packaging/host/linux/config/plank-host.conf)
at both paths and applies the configuration flags only to the active copy.

## Classify failures correctly

The macOS Host requires FileVault off for access after restart. Introduction
explains this requirement. After installation is authorized, the preinstall
guard requires a successful read-only query confirming FileVault off before
any service shutdown or state initialization. This also protects CLI installs.
Installer may show a generic failure when blocked; inspect Installer Log for
the FileVault explanation rather than treating it as a signing/build defect.
Do not disable encryption automatically. There is no custom Requirements page
or early external-script hook: either would add an executable-preflight consent
prompt. Finished-PKG gates reject Installer plug-ins and verify the retained
preinstall safeguard. Confirm actual wizard presentation separately as described
in the macOS build runbook.

macOS Finder's prohibited icon / "damaged or incomplete" can be inaccessible
bundle metadata, not a corrupt binary or rejected notarization. Host 1.0.103
contained owner-only bundle directories and resources inherited from umask 077.
Root signature/notary checks did not prove ordinary desktop users could read
the app. Build assembly now scopes public resources to umask 022, including
codesign's generated seal. `check-macos-host-permissions.py` independently checks
the app, staged payload and the finished PKG's BOM and extracted payload.
Directories must be 0755, resources 0644, executable/uninstaller 0755; symlinks
and unexpected executable/write permissions fail. CI assembles an ad-hoc Host
bundle under caller umask 077 and tests an unsigned PKG roundtrip. These are
not distribution signing or live installation passes. Never broaden installed
private keys, configuration or log permissions to repair a public app bundle.

The macOS Host distribution recommends restarting through Installer. The final
PKG gate requires `installer -query RestartAction -pkg PACKAGE` to report
`RecommendRestart`. Restarting loads an updated microphone driver; the installed
binary hash alone does not prove Core Audio has loaded that version. Users can
defer the restart. Package scripts must not reboot or restart audio services.

A compiler, linker, package gate, or nonzero packaging-script exit is a build
failure. A later ad hoc inspection command is a validation-command failure and
does not invalidate an already successful build unless it exposes a package
defect.

A visible Client launcher is not proof that its bookmark page loaded. A nested
QML error can leave an empty page, hide Add and break Back while the application
continues discovery and reports its outer window ready. In particular,
`QQmlComponent: Component is not ready`, `QML StackView: initialItem/pop:` and
`Property value set multiple times` are failures, not harmless UI warnings.
The full-launcher gate must require both outer-window readiness and
`PLANK bookmark page ready`, and reject these errors before packaging. Preserve
existing settings when diagnosing this symptom; an empty UI does not establish
that saved bookmarks were deleted.

The Qt client initializes a GUI platform before handling `--version`. Over a
headless SSH connection, invoking it without a platform override aborts with
`could not connect to display`. Always run a package-tree version check as:

```bash
package_tree=${PLANK_PACKAGE_TREE:?set the extracted Client package tree}
QT_QPA_PLATFORM=offscreen \
env -u LD_LIBRARY_PATH \
  "$package_tree/usr/bin/plank-client" --version
```

`scripts/package/build-client-deb.sh` performs this check automatically and requires
the exact effective version described below. It also confirms that
the packaged icon is byte-for-byte identical to the approved client logo.

Do not apply that ad hoc invocation to an uninstalled Host on linux-host-builder. The
Host reads its administrator configuration before dispatching `--version`,
so it aborts when `/etc/plank/host.conf` is absent. That is a diagnostic-command
failure, not a compile/package failure; do not install a Host configuration on
the builder to work around it. Verify RPM version, the production compile's
`PROJECT_VERSION`, and the extracted media binary's embedded version instead.
Distinguish `/usr/bin/plank-host` (launcher script) from
`/usr/libexec/plank/plank-host` (media ELF) when recording payload hashes.

## Focused Linux Host regression builds

After the production RPM is built, `test-linux-host-input.sh` builds component
fixtures from the same pinned Host source. It runs the existing input, raw-HID,
normalized pen, retained-session and reliable-queue tests against the fake UHID
backend, plus production crypto and UTF-8 logging checks. Each suite is repeated
25 times. Product input defaults are shared with the fixture, not copied.
The job no longer recompiles the full media/CUDA Host with coverage merely to
run input/crypto filters. Full Host tests remain available through BUILD_TESTS;
RPM binaries are still built with BUILD_TESTS=OFF.

## Native transport lifecycle qualification

After transport changes run `bash scripts/build/local/extra-linux.sh transport`
on the Linux Builder. This checks the packaged UDP requests, locked vendor
sources, telemetry, Telegraf parsing, FFI, stalls and all three loss matrices.
For the separate clipboard and Vulkan regressions use the same command with
`clipboard` or `vulkan` in place of `transport`.

Check both default and diagnostic features before building packages.
Video FEC is source-first on every platform, with no selection flag or
alternate sender. A default build alone does not compile
feature-only diagnostic fields. With the pinned dependencies prepared, run:

```bash
cargo clippy --locked --offline --manifest-path protocol/plank-transport/Cargo.toml \
  --all-targets -- -D warnings
cargo clippy --locked --offline --manifest-path protocol/plank-transport/Cargo.toml \
  --all-targets --features quinn-telemetry,sender-timing -- -D warnings
```

The Linux Host build runs the vendored Quinn DATAGRAM boundary/accounting tests
before compilation. Prepare its test-only dependencies with
`cargo fetch --locked --target x86_64-unknown-linux-gnu --manifest-path third_party/quinn-proto-0.11.19/Cargo.toml`
alongside the production transport fetch. Hosted bootstrap does this
automatically. These use the vendor's separate lockfile and test archive, never
the production link inputs.

The native transport bootstrap and package preflights verify the resolved
`quinn-udp` crate and its patched Unix receive source. The transport
qualification workflow runs the vendored UDP tests on Linux and on macOS with
both single and batched receive. A separate two-sender loopback test uses the
production lockfile to check the decoded source addresses and ports.

The native loss matrix requires three consecutive release-mode passes for the
selected shipping rate policy, with no retry after failure. The loopback runner defaults to release;
an explicitly requested debug run is diagnostic, not performance qualification.
Each pass sends exactly 150 Mbps of payload at 60 fps: 312,500 bytes per frame,
180 frames (three seconds) at each of 0/0.5/1/3/5% induced loss. Every pass
requires all 900 payloads byte-for-byte in order and zero unrecovered source
symbols, plus these fixed performance gates **at every loss level**:

- Submitted and received payload throughput at least 142.5 Mbps (95% of nominal).
- p95 scheduled-frame-to-complete-frame delivery at most 50 ms.
- Maximum scheduled submission and delivery at most 100 ms.
- Maximum receive gap at most 100 ms, including across loss-phase boundaries.

One continuous 60 Hz schedule supplies the timing origin: a delayed send must
not reset its deadline, lower the offered load, or disguise accumulated latency.
Send/receive waits use absolute 100 ms deadlines; measured completion times also
catch synchronous work that an async timeout cannot preempt. Per-phase output
includes submitted/received payload rates, received frame rate, worst submission,
p95/worst delivery, worst receive gap, completion duration and pass/fail. These
are loopback regression bounds, not WAN or glass-to-glass latency guarantees;
payload rates exclude FEC, QUIC and IP overhead. Deterministic unit tests prove
that slow senders, catch-up stalls and delayed phases fail even when all frames
eventually arrive. The matrix's fixed-size frames and evenly spaced proxy drops
do not replace hardware, variable-keyframe, burst-loss or WAN soak testing.

For macOS, the operator assigned this strict performance gate to the authorized
development Mac. Hosted workers failed it with both unchanged main and the
candidate; the same candidate executable passed on the development Mac. Keep
the numerical requirements unchanged. Hosted Mac builds run parser/state,
source/repair equivalence, reliable recovery and C ABI checks with
`run-plank-transport-native-loopback.sh --functional-only`. The Linux builder
continues to run the full suite, including performance.

Manually dispatch the [hosted transport workflow](github-builds.md#standalone-qualification)
at the same pushed commit to obtain the Mac executable. The credential-free
`dependency-tests / transport-macos` job exports
`macos-transport-qualification-<run-id>`. Verify its source commit, Kymux tree,
SHA-256 and `sender-timing` feature selection against the Mac Host candidate.
Copy only that prebuilt test executable, `probes/macos/loopback-cert.cnf` and
`scripts/test/run-prebuilt-native-loss.sh` to a private scratch directory on the
authorized Mac. Invoke the script with absolute paths to the executable and
certificate configuration; it creates/removes ephemeral loopback credentials
and requires all three 900-frame matrices. Do not compile or install there.
Preserve Terminal and active Host sessions, retain the report, and remove the
temporary files. Package signing does not establish this performance gate or
installed streaming acceptance; record both separately.

Its dedicated test-only proxy reports
the effective socket receive buffer and Linux per-socket kernel drops separately
from deliberately injected loss. `controlled_loss_only=false` means extra local
drops occurred (or the counter is unavailable on that OS); do not describe that
run as an exact-loss measurement. A complete recovery pass still exercises at
least the deliberate loss. Any frame failure remains a failure, regardless of
proxy drops. Do not loosen assertions, add retries, tune machine-wide sysctls,
or change product pacing/FEC/latency to hide a fixture limitation.

The Linux Host and Ubuntu Client ship two editable files in `/etc/sysctl.d/`.
Linux doubles explicit socket requests for accounting. Compare the OS grant
logged at connection startup with the expected values below.

| Policy file | Kernel ceiling | PLANK request in bytes | Expected readback in bytes |
| --- | --- | ---: | ---: |
| `10-plank-receive-buffer.conf` | `net.core.rmem_max` | 4194304 | 8388608 |
| `10-plank-send-buffer.conf` | `net.core.wmem_max` | 2097152 | 4194304 |

An upgrade adds the send policy independently of edits to the receive file.
The installer applies each key separately when its live ceiling is too low.
It preserves higher live ceilings and honors later administrator overrides.
Keep higher persistent values in these files or later sysctl.d files for boot.
The system defaults, network-device queues, Quinn queue and pacing stay unchanged.
Removal leaves the live kernel values alone. DEB removal retains conffiles
until purge.

Check a new session after deployment. A lower ceiling can cap a successful
request. The transport keeps an existing larger grant and leaves the send
buffer alone if it cannot read the ceiling. The disposable Ubuntu transport
runner applies the packaged floors and checks both endpoints through the C
API. Other test environments may report a cap. Keep the original loss and
latency assertions in force. Correlate UDP errors with session-specific
queue evictions, post-FEC loss and delivery delays before attributing drops.

For native transport lifecycle changes, run the Rust completion tests and the
real C ABI stress runner on Linux and the dedicated Mac:
`bash scripts/test/run-peer-close-stress.sh ABSOLUTE_ARCHIVE NEW_OUTPUT 50`.
It executes 100 active/setup-promoted connection cases and stops on the first
failure. Do not interpret KyNet's orderly `closed() -> Ok(())` as a local stop:
only an explicit local stop request may produce `Stopped`; a peer close must
deliver queued control followed by a terminal receive error. A result of
`TIMEOUT` with state 7 (`Stopped`) and no error is the fixed 1.0.97 failure
signature, not proof of congestion or a missing close packet. See
[qualification](../reviews/peer-close-qualification.md). Keep the 2-second bound;
do not add retries to make this gate pass.

## Source snapshots

Select one PLANK commit for the product, protocol, packaging and tests. Hosted
jobs check it out automatically. For a prepared local builder, fetch a published
revision into the canonical checkout and create one clean detached worktree.
An unpublished revision can be transferred as a single verified Git bundle.

```bash
# On the authoring machine, on the candidate branch.
candidate_ref=$(git symbolic-ref HEAD)
git bundle create "$PLANK_WORK_ROOT/plank-candidate.bundle" "$candidate_ref"
sha256sum "$PLANK_WORK_ROOT/plank-candidate.bundle"
git bundle list-heads "$PLANK_WORK_ROOT/plank-candidate.bundle"
```

On the builder, verify the transferred SHA-256, then use the ref and commit
recorded by the author. A bundle may omit a symbolic HEAD.

```bash
bundle="$PLANK_WORK_ROOT/plank-candidate.bundle"
git -C "$PLANK_CANONICAL_ROOT" bundle verify "$bundle"
git -C "$PLANK_CANONICAL_ROOT" fetch --recurse-submodules=no "$bundle" "$candidate_ref"
test "$(git -C "$PLANK_CANONICAL_ROOT" rev-parse FETCH_HEAD)" = "$candidate_commit"
root_worktree="$PLANK_WORK_ROOT/root-candidate"
git -C "$PLANK_CANONICAL_ROOT" worktree add --detach "$root_worktree" "$candidate_commit"
```

Initialize the chosen product’s upstream dependencies in the new worktree.
The commands below reuse the verified canonical copies and prepared libraries.
Set `PLANK_BUILD_BRANCH` to the originating branch in a detached checkout.
Monitor foreground builds by the original job or process ID.

## Client DEB — linux-client-builder only

Use the [Linux Builder](local-linux.md#installable-builds) for the Ubuntu
Client. Run `scripts/build/local-linux.sh client candidate` on a clean
feature branch or `scripts/build/local-linux.sh client release` on clean,
pushed `main`. The runner checks components, sanitizers, compositor and
launcher, then packages the exact tested `plank-client` binary.
For an explicit hosted comparison or fallback, check existing runs for
the pushed revision before using `bash scripts/ci/dispatch.sh linux-client`.
No production package is installed on a builder; the upgrade fixture uses
synthetic payloads in a disposable dpkg root. The finished-package identity
gate rejects the retired separate Qt namespace. Existing ordinary Client
settings, trust and policy are retained. Do not copy the experimental profile
over them; quit/remove the old `plank-client-qt` test package separately.

### Quick Ubuntu test candidate

Run this on a clean, committed lowercase feature branch to get an installable test build.

```bash
scripts/build/local-linux.sh client candidate --quick
```

This option is local to the Ubuntu Client. It excludes `main`, `release`,
`release-*`, `dev-local` and `local-verification`. It builds the full application
with the normal source, binary, runtime and DEB checks. It also runs
package-upgrade fixtures, Wacom tests with sanitizers, an offscreen
headless-bookmark check and the real Wayland launcher and shutdown checks.
It defers the extended Qt session component, sanitizer, scaling, multi-screen
and additional offscreen layout suites.

Find quick and full Ubuntu installers in
`artifacts/packages/candidates/<version>-<branch>/linux/`. The per-package
`validation.level` in the version’s `manifest.json` distinguishes `quick`
from `full`. A quick DEB has a `QUICK-CANDIDATE.txt` receipt beside it.
The Mac installer in `macos/` has its own validation record.

Use `scripts/build/local-linux.sh client verify` on the original commit for
full checks in scratch space. This leaves the quick DEB and its validation
unchanged. The collector rejects different bytes, provenance or check
levels at an occupied filename. Use a new version for a different installer.
A release requires a fresh `scripts/build/local-linux.sh client release`
build from pushed `main` and the applicable hardware acceptance. Never
promote or relabel a quick DEB.

### Full Ubuntu checks and diagnostics

Ordinary hosted builds reuse exact prepared dependencies and a separate bounded
sccache store for C/C++/Rust results. They still configure clean build trees,
run every qualification gate, link and package afresh. The compiler-cache report
is in `qt-session-reports/compiler-cache.{txt,json}`. Use `--clean-bootstrap`
only when deliberately qualifying an uncached build; it bypasses both caches.
See `github-builds.md` for invalidation inputs and trusted-save boundaries.

The job is named `linux-client`. Inspect the failed step and its evidence before describing a
failure as a live Qt runtime defect. Two .053 failures established these checks:

- `wacom.log` and `wacom-asan.log` cover the real Linux raw-HID adapter with
  link-wrapped device I/O. Fortified builds may call `__read_chk`/`__poll_chk`
  instead of `read`/`poll`; preserve both wrapper paths and their bounds checks.
  The runner prints the object's unresolved I/O symbols for diagnosis. Do not
  disable fortification, sanitizers or assertions to bypass a fixture failure.
- Renaming a production input function also requires updating the package
  preflight and its positive/negative fixtures in `tests/ci/test_qt_session.py`.
  Run `python3 -m unittest discover -s tests/ci -v` before dispatch. A stale
  function-name guard is a packaging failure, not evidence that the preceding
  Wacom tests failed; correct the guard rather than removing it.

Normal and sanitized Wacom coverage includes stable USB interface ordering,
complete descriptor inventory, pen evdev readiness, I/O loss and reconnects.
These tests do not prove that Flame retains its tablet registration after an
actual USB rebind; that remains a separate hardware acceptance step.

The Ubuntu Client uses direct PipeWire playback. Full verification runs
PipeWire and WirePlumber against a private null sink in the disposable
test environment. It checks PCM, clock drift and stream lifecycle both
normally and under sanitizers. The Ubuntu build must contain
`app/release/pipewire.o`, not
`app/release/sdlaud.o`. No SDL library may appear in the executable's dependency
closure. Neither
daemon tests nor simulated clock drift qualify audible playback/A/V sync:
require the operator's real-output listening test and long soak afterward.

Qt candidate .050 disables Qt Wayland's missing-parent-frame-callback exposure
heuristic within that process. A fully covered raster shell can receive no
callbacks while its visible native video child still does; Qt 6.10.2 otherwise
marks both inexposed. Failure signature: decoded test frame delivered, no
synchronization/draw/swap, and `delivery_exposed=0`. The hosted standalone
presenter lifecycle probe reproduces this on Intel hardware independently of
audio or Host connectivity. Preserve normal hide/minimize behavior and the
two-second exact-format gate; never mask this by increasing the deadline or
accepting an RGB8 intermediate. An explicit
`QT_WAYLAND_FRAME_CALLBACK_TIMEOUT` environment value is diagnostic-only and
overrides the Qt Client's default zero.

Every PLANK application reads [packaging/VERSION](../../../packaging/VERSION).
Use three numeric components, for example `1.7.2`. Increment this file once
for a coordinated release. The native Apple apps retain their own upload
build numbers. Preserve historical zero padding when reading old artifacts.
Internal dependency/crate versions and protocol negotiation are separate.
Set PLANK_BUILD_BRANCH explicitly on detached snapshots: main produces
an unqualified version; a feature branch adds its lowercase kebab-case name to
package filenames and visible application versions. Never relabel a candidate
after merging; rebuild from main. RPM feature Release values sort below the
same-version main package; Debian feature versions sort above it and require
an explicit downgrade when replacing them at the same base version.

For the explicitly authorized .52 frame-flow diagnostic, export
`PLANK_CLIENT_FRAME_FLOW_TRACE=1` before `build-client-package-binaries.sh`.
Default0 leaves tracing disabled. This passes `CONFIG+=plank-frame-flow-trace`
to qmake; require `PLANK_FRAME_FLOW_TRACE` in the app Makefile and the numeric
`PLANK frame-flow` marker in the finished ELF. No transport feature or Host
change is needed. Use this diagnostic Client with the retained .51 Mac Host.
The trace stores at most49152 numeric records per lane and120seconds per
receive/decoder/render instance. It flushes at teardown to existing Client
logs, not to a new file or endpoint. Memory is bounded, no frame payload or
input/credentials/addresses are captured, and no per-frame trace logging occurs
during ordinary playback. A decoder reset can flush its retired instance.
Decode/render queue policy is unchanged. Record instrumentation overhead as
unqualified until compared; this is not a production-default feature.
Run `tests/protocol/client-frame-flow.cpp` plus
`tests/protocol/test-client-frame-flow.py`; after user disconnect, analyze the
complete Client product log with `scripts/test/analyze-client-frame-flow.py`.
The parser handles interleaved lane flushes and rejects incomplete traces.
Existing AVFrame presentation timestamps have millisecond precision, so render
joins use that precision and flag duplicate receive timestamps as ambiguous.

The `linux-client-builder` role uses Qt 6.10.2 and private FFmpeg 9.0.3.
The Linux runner manages the prepared tree. The standalone maintenance
commands below refer to it as `$PLANK_CLIENT_FFMPEG_WORK`.
Reserve `client-test-machine` for installation and functional tests.
The prepared FFmpeg source must contain the tracked identity-GBR hardware
decode patch under
`apps/client/app/deploy/linux/ffmpeg-patches/`; the Client package
preflight verifies the patch and fails before qmake if it is missing. Do not
recreate the prepared FFmpeg tree from the upstream archive without running
`scripts/build/build-client-ffmpeg.sh` to apply that product patch.

The PLANK native transport additionally requires the Rust channel in `rust-toolchain.toml` and the
retained Cargo source cache. That cache includes the exact `kywasmtime` Git
database/checkout and every registry crate resolved by the pinned KyProto
lockfile. Export these paths before qmake or either package script; do not let
a clean worktree download a toolchain or crate:

```bash
export RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export CARGO_HOME="$PLANK_CARGO_ROOT"
export PATH="$CARGO_HOME/bin:$PATH"
source "$PLANK_SOURCE_ROOT/scripts/build/rust-toolchain.sh"
plank_require_rust "$PLANK_SOURCE_ROOT"
```

Before the first qmake invocation in a clean candidate, prove the retained
cache with a target-specific offline build. `cargo fetch --offline` is not a
valid preflight: it resolves irrelevant cross-platform packages such as
`windows-sys` that the qualified Linux target does not build.

```bash
cargo_preflight="$PLANK_WORK_ROOT/cargo-preflight-candidate"
CARGO_TARGET_DIR="$cargo_preflight" \
  cargo build --release --locked --offline \
    --target x86_64-unknown-linux-gnu \
    --manifest-path "$root_worktree/protocol/plank-transport/Cargo.toml"
```

Ubuntu session playback is direct PipeWire, not SDL's audio renderer or a
PulseAudio compatibility path. Full Ubuntu verification exercises the
real PipeWire renderer against an isolated null sink, along with clock/drift
and sanitizer fixtures. Live validation must still use the actual output
device, audible playback and an extended A/V synchronization soak.

Mac playback and microphone use native Core Audio. Both platforms retain the
shared A/V clock/resampling policy. Do not restore libsoundio, SDL audio, or
qualify playback with the retired SDL probe. Native callback fixtures and
synthetic microphone input exercise lifecycle and bounded buffering without
opening hardware on a hosted worker.

For a non-interactive diagnostic screenshot of the Client hardware-test target
under GNOME Wayland, do not retry `gnome-screenshot` over SSH: GNOME rejects
that caller and its X11 fallback cannot see native Wayland surfaces. Capture
and detile the Intel primary scanout through VA-API instead:

```bash
sudo ffmpeg -hide_banner -loglevel error \
  -vaapi_device /dev/dri/renderD128 \
  -f kmsgrab -device /dev/dri/card1 -format x2rgb10le -i - \
  -vf 'hwmap=derive_device=vaapi,scale_vaapi=format=bgra,hwdownload,format=bgra' \
  -frames:v 1 -update 1 -y /tmp/plank-screen.png
```

This captures compositor content, including the toolbar child and any remote
cursor already present in the decoded frame. Intel exposes the real local
pointer on a separate KMS cursor plane, so the primary-plane PNG alone omits
that pointer. Inspect `/sys/kernel/debug/dri/1/state` for the active
`cursor A` plane and its `crtc-pos` only when a diagnostic explicitly needs a
separate cursor-plane capture. Do not use the raw tiled framebuffer download;
without the VA-API map/scale step it produces patterned garbage.

The qualified Qt executable is the NUC's `/usr/bin/qmake6`; do not assume a
home-directory Qt installation. The prepared FFmpeg CLI, when an explicit
version probe is needed, is at
`$PLANK_CLIENT_FFMPEG_WORK/install/bin/ffmpeg` (not
`bin/ffmpeg` directly under the work-directory root). The build scripts consume
the matching `install/include`, `install/lib`, and pkg-config metadata.
The bootstrap may retain the checksum-verified release archive under the
dependency root. Do not redownload FFmpeg during an ordinary candidate build.
Packaging checks
the prepared source's `VERSION` and `RELEASE` identity and requires exactly
9.0.3 before reusing its installed libraries.

The prepared tree's pkg-config metadata must name its current PLANK path. A
directory rename does not relocate the absolute prefix embedded by FFmpeg's
configure/install step; stale metadata silently sends the linker to the OS
FFmpeg and is rejected later by the private-FFmpeg SONAME gate. Check this
before creating the package build directory:

```bash
ffmpeg_work="$PLANK_CLIENT_FFMPEG_WORK"
test "$(PKG_CONFIG_PATH="$ffmpeg_work/install/lib/pkgconfig" \
  pkg-config --variable=prefix libavcodec)" = "$ffmpeg_work/install"
test "$(PKG_CONFIG_PATH="$ffmpeg_work/install/lib/pkgconfig" \
  pkg-config --variable=libdir libavcodec)" = "$ffmpeg_work/install/lib"
```

If either check fails, stop before qmake and repair or regenerate the retained
prepared tree once. Do not let an ordinary candidate fall back to distro
FFmpeg, and do not classify the later SONAME gate as a compiler failure.

The PLANK encoding profile is selected per bookmark. Decoder choice
is not configurable: the client first performs a real test decode through each
available exact-format hardware path, validates the decoded surface's bit
depth and chroma geometry (plus full-range identity metadata for identity GBR),
and permits exact-format FFmpeg software decoding only for H.264. HEVC must
pass hardware decoding and presentation or fail clearly. The package gate
rejects a restored global decoder preference or CLI override and requires the
test-frame validation path. A generic codec-family capability claim is not an
acceptance result, and the client must never change the bookmark profile to
make a decoder probe succeed.

Run the following commands only inside an SSH shell on the Linux Client builder and
make the machine identity the first hard gate. Do not rely on local and remote
paths being different enough to catch a missing SSH wrapper:

```bash
test "$(hostname)" = "${PLANK_EXPECTED_CLIENT_BUILDER:?set the builder hostname in your private environment}"
```

Start with the candidate worktree from the source snapshot procedure.

Build focused qmake/Qt tests in their own shadow directories outside
`client_build`. The package binary script requires `client_build` to be a new,
nonexistent directory and correctly rejects it if a prior test or ad hoc probe
has populated it. A focused test pass does not make that occupied directory a
valid package build tree; keep the test result and start packaging with a
separate new path.

The Client, its streaming core and the parent protocol headers must
come from the same candidate checkout.

```bash
root_worktree="$PLANK_WORK_ROOT/root-candidate"
client_worktree="$root_worktree/apps/client"
client_build="$PLANK_WORK_ROOT/client-build-candidate"
client_artifacts="$PLANK_WORK_ROOT/client-artifacts-candidate"
ffmpeg_work="$PLANK_CLIENT_FFMPEG_WORK"
test -z "$(git -C "$root_worktree" status --porcelain)"

"$root_worktree/scripts/build/build-client-package-binaries.sh" \
  "$client_worktree" "$ffmpeg_work" "$client_build"
"$root_worktree/scripts/package/build-client-deb.sh" \
  "$client_build/app/plank-client" "$ffmpeg_work" \
  "$client_artifacts" "$client_worktree"
```

Direct packaging alone records `validation.level` as `package-only` on a
candidate. Use the local builder command for quick or full validation.
Use a new, nonexistent build directory for each candidate. Reuse the prepared
FFmpeg work directory. Do not build on the End-User NUC, and do not remotely
install its DEB without explicit user authorization.

A successful `linux-client-builder` package run ends with the uninstalled DEB and all
package-tree gates passing. Do not install it on `linux-client-builder`. Record its
size and SHA-256, and inspect its metadata and manifest before transfer:

On Ubuntu's merged-`/usr` layout, `dpkg-shlibdeps` can warn that the libc6
diversion between `/lib64/ld-linux-x86-64.so.2` and its `.usr-is-merged` path
may affect output. If dependency generation completes and the subsequent
runtime-dependency, private-FFmpeg, RUNPATH, and DEB-manifest gates all pass,
classify those two diversion messages as packaging-tool noise rather than a
build failure.

```bash
source "$root_worktree/scripts/package/package-version.sh"
plank_load_package_version "$root_worktree"
client_deb="$client_artifacts/plank-client_${PLANK_PACKAGE_VERSION}_amd64.deb"
test -f "$client_deb"
client_deb_sha_file="$client_deb.sha256"
(
  cd "$(dirname "$client_deb")"
  sha256sum "$(basename "$client_deb")" > "$(basename "$client_deb_sha_file")"
  sha256sum --check "$(basename "$client_deb_sha_file")"
)
dpkg-deb --info "$client_deb"
dpkg-deb --contents "$client_deb"
```

Transfer that exact DEB and its `.sha256` sidecar to
`client-test-machine`. The
Client is interactive and must not autostart. Its one-time transition from the
old user-service package is complete; do not purge the package during recurring
candidate installs. Install through APT so dependency transitions, including
the conflict between the free and non-free Intel media drivers, are resolved
atomically. Verify the transferred hash before installation, then verify the
embedded version, installed binary hash, private RUNPATH, absence of the
packaged unit, and inactive legacy service:

```bash
client_deb=${PLANK_CLIENT_DEB:?set the transferred DEB path}
client_deb_sha_file="$client_deb.sha256"
test -f "$client_deb" && test -f "$client_deb_sha_file"
(
  cd "$(dirname "$client_deb")"
  sha256sum --check "$(basename "$client_deb_sha_file")"
)

sudo apt-get install -y "$client_deb"
QT_QPA_PLATFORM=offscreen \
env -u LD_LIBRARY_PATH /usr/bin/plank-client --version
sha256sum /usr/bin/plank-client
readelf -d /usr/bin/plank-client | grep -F '$ORIGIN/../lib/plank'
systemctl --user daemon-reload
test ! -e /usr/lib/systemd/user/plank-client.service
if systemctl --user is-active --quiet plank-client.service; then
  echo "legacy PLANK client service remains active" >&2
  exit 1
fi
if systemctl --user is-enabled --quiet plank-client.service 2>/dev/null; then
  echo "legacy PLANK client service remains enabled" >&2
  exit 1
fi
```

Automated candidate installation is allowed only on `client-test-machine`.
End-User NUCs remain clean manual-install/test targets.

After the candidate is accepted, its DEB and SHA-256 are retained in the root
repository’s `artifacts/packages/`, verify the source commit has been pushed.
Remove the clean, registered candidate worktree and its exact build outputs.

```bash
root_worktree="$PLANK_WORK_ROOT/root-candidate"
git -C "$PLANK_CANONICAL_ROOT" worktree remove --force "$root_worktree"
git -C "$PLANK_CANONICAL_ROOT" worktree prune

for candidate_path in \
  "$PLANK_WORK_ROOT/cargo-preflight-candidate" \
  "$PLANK_WORK_ROOT/client-build-candidate" \
  "$PLANK_WORK_ROOT/client-artifacts-candidate" \
  "$PLANK_WORK_ROOT/candidate-bundles"; do
  case $candidate_path in
    "$PLANK_WORK_ROOT"/*) ;;
    *) echo "refusing cleanup outside PLANK_WORK_ROOT" >&2; exit 1 ;;
  esac
  if [[ -e $candidate_path ]]; then
    find "$candidate_path" -depth -delete
  fi
done
```

Remove exact candidate-specific logs by the same guarded pattern.

The steady-state `linux-client-builder` state is defined by its path manifest and should
contain only these persistent classes:

```text
$PLANK_CANONICAL_ROOT
$PLANK_CLIENT_FFMPEG_WORK
$PLANK_RUSTUP_ROOT
$PLANK_CARGO_ROOT
```

Create candidate worktrees, builds, artifact staging, preflight outputs, and
bundles only beneath `$PLANK_WORK_ROOT`, and remove their exact paths after
acceptance. Never use runtime settings or logs from a test Client as build
inputs.

Host-aware bookmark candidates run the `outputtopology` and `hostchoices`
Qt tests as part of package preflight. The former uses `PLANK_REPO_ROOT` for
protocol fixtures; the latter uses `PLANK_CLIENT_SOURCE` for the actual shared
QML chooser. Headless QML tests use offscreen/software rendering. These gates
cover capability filtering and native-pixel Mac matching, not hardware display
or input acceptance.

The client package gates also enforce absence of the removed workstation
details dump and legacy local Wake-on-LAN path. Packed BT.709 candidates also
run the exact tuple policy and actual EGL shader pixel tests offscreen on
linux-client-builder. This software-GL build gate does not replace Intel VA-API hardware
decode/import and live playback acceptance; see
`docs/architecture/vaapi-bt709-presentation.md`.

## Host RPM — linux-host-builder only

Use `scripts/build/local-linux.sh host candidate` on a clean feature branch
or `scripts/build/local-linux.sh host release` on clean, pushed `main`.
The [Linux Builder](local-linux.md) runs the Rocky toolchain in a separate
container from the Ubuntu Client.

Host candidates require CUDA 13.2 Update 2 (NVCC 13.2.86), with the exact RPM
component set in `scripts/build/host-cuda.sh`. Run its verifier before costly
work; packaging repeats it. The operator reports 1.1.039 working on the new
595.104.02 driver baseline, but the rebuilt CUDA candidate still requires
hardware color/scaling/capture/encode qualification. Preserve the full CUDA
architecture list and NVENC API 13.0.19 headers. No encoder settings change.
The dependency cache already fingerprints NVCC and installed RPM versions, so
old Host FFmpeg cache entries cannot be reused with the new toolchain; Rust,
Cargo and Boost cache groups are independent.

Host packaging selects `PLANK_TRANSPORT_CARGO_FEATURES=quinn-telemetry` by
default. The application datagram pacer and platform-specific fast-send switches
have been removed. All builds use the same 1 Gbps floor for the Host's
RTT-bounded Quinn window budget; encoder target, FEC, queues and MTU remain
independent. Quinn still schedules packets. There is no paced comparison build
to select, and the package always verifies its sender-budget marker.
The historical experiment is retained in `docs/development/plans/linux-fast-send.plan`;
do not reuse its removed feature flags. The simultaneous RaptorQ 2 upgrade
requires matching Host/Client builds; do not apply the old host-only deployment
assumption to that wire change.

Host packaging runs Rust unit tests and the real native/C ABI loopbacks against
its selected Cargo features in the same `plank-transport-cargo` target directory.
Packaging requires Rust unit tests, all three
native loss matrices with unchanged recovery/performance limits, and the C ABI
checks. A failure in the shipping policy stops packaging. No retired pacer
implementation or comparison selection remains.
Standalone loopback runners also accept `PLANK_TRANSPORT_CARGO_FEATURES`; an
unset value exercises default Cargo features with the same sender policy,
without the optional telemetry/timing instrumentation. Source-first FEC is
always used. Both Host builders run the same functional loopback checks; Mac
performance uses the prebuilt executable on authorized hardware as specified
above. The source iterator is compared with the pinned RaptorQ library, including
symbol boundaries, multi-block/sub-block padding, reordered/lost originals
and repairs. Preparation timings are CPU-only measurements, not WAN latency.
The loss fixture uses controlled receiver-side omissions, not a real WAN.
Do not report its results as ten-minute or interactive hardware qualification.

`209/STDOUT` with `Failed to set up standard output: No such file or directory`
can mean `/var/log/plank` is missing, even when the unit has `LogsDirectory=plank`.
systemd 252 opens `StandardOutput=append:` before creating managed directories.
The Host RPM must install and own `/var/log/plank` as `root:root` mode `0700`;
`host_rpm_log_directory_gate=pass` verifies the finished RPM metadata. Do not
rely on an existing test machine's log directory to qualify a fresh install.
When changing this path, test installation with the directory initially absent.
An `ExecStartPre=mkdir` in the same unit cannot repair this ordering, because
its standard output is set up first too.

To recover an affected installed Host, create that exact directory with
`sudo install -d -o root -g root -m 0700 /var/log/plank`, reset the failed Host
and PAM units, and start them. Do not restart GDM or reboot automatically.
Display preparation is a boot-layout operation; inspect current session state
before running it outside boot.

Build from a clean root worktree, build directory, and artifact directory under
`$PLANK_WORK_ROOT` on `linux-host-builder`; all of those paths must be local storage.
Give each build a private temporary directory inside its local build tree and
export it as `TMPDIR`; GCC otherwise places large assembler intermediates in
the shared `/tmp` namespace, where unrelated cleanup can invalidate a running
build. The package script defaults to eight jobs, and the current `linux-host-builder`
qualification uses eight. Keep the complete CUDA architecture set; do not
trade future hardware coverage for a shorter candidate build.

Reuse the prepared, Git-ignored Sunshine FFmpeg tree and the persistent,
root-owned local Boost 1.92.0 source at `$PLANK_HOST_BOOST_ROOT`. Both are
recreated once by `docs/development/build/builder-vm-bootstrap.md` and verified before reuse; do
not copy them from an old builder, compile from NFS, or make an ordinary clean
candidate download them again. A build spending many minutes with compiler
tasks in uninterruptible I/O indicates that one of those paths is not local.
The Host package preflight independently reverse-checks every tracked active
build-deps patch against the generated source at `$PLANK_HOST_FFMPEG_BUILD`.
Missing, partly applied, or source-incompatible patches are package-stopping
errors; installed static libraries alone are not sufficient provenance.

The PLANK native transport also uses the pinned Rust toolchain and the builder’s Cargo cache. Export them before configuration so CMake records a
stable Cargo path rather than a disposable `/tmp` shim:

```bash
export RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export CARGO_HOME="$PLANK_CARGO_ROOT"
export PATH="$CARGO_HOME/bin:$PATH"
source "$PLANK_SOURCE_ROOT/scripts/build/rust-toolchain.sh"
plank_require_rust "$PLANK_SOURCE_ROOT"
```

The host package script pins both `CMAKE_CXX_COMPILER` and
`CMAKE_CUDA_HOST_COMPILER` to GCC Toolset 14. Do not remove the CUDA host pin:
otherwise NVCC can auto-detect the Rocky system GCC 11 toolchain, add its
implicit library directory ahead of GCC 14, and make `-static-libstdc++` select
the incompatible GCC 11 archive at final link. Missing
`std::__cxx11::basic_string::_M_replace_cold` or `_Float128` `std::to_chars`
symbols are this compiler/library mismatch, not a source-code failure.

Standalone PAM descriptor tests must also use the Host's **C++23** language
mode. A `std::byteswap` error with GCC 14 can mean the test command still uses
`-std=c++20`; changing compiler versions or removing the test is not the fix.
The root CI policy checks this command against the PAM CMake suite's standard.

Do not validate a changed Host branch by directly rebuilding a canonical Host
build directory after switching branches. CMake's glob check can reconfigure
that directory without the root package script's PLANK transport include
path, producing a misleading `plank_transport.h: No such file or
directory` error. Use the clean root worktree and `build-host-rpm.sh` sequence
below; it supplies and validates the synchronized transport source explicitly.

Boost 1.89 exports its header-only target as `Boost::headers`, while the
retained Simple-Web-Server revision still requests the established
`Boost::boost` name. `cmake/dependencies/Boost_Sunshine.cmake` deliberately
provides that compatibility target after loading the prepared Boost source. A
CMake generation error saying that `simple-web-server` contains a missing
`Boost::boost` target means the candidate predates that integration fix; do
not redownload Boost or reuse an older configured build directory.

The isolated Linux input fixture must link its header-only Boost consumers
(`Boost::asio`, `Boost::endian`, `Boost::format`) as well as the compiled
libraries. `BOOST_INCLUDE_LIBRARIES` alone does not propagate their include
directories. Missing `boost/asio.hpp` or `boost/format.hpp` in this fixture is
a target dependency omission, not a missing download. A builder with distro
Boost headers can mask it; verify compiler dependency files contain no
`/usr/include/boost/` paths after rebuilding the fixture.

The `operator` account on `hardware-test-host` uses a C-shell login environment. When deploying
or validating there, invoke `/bin/bash -s` explicitly and send the script to
that shell. Do not pass Bash constructs such
as `set -euo pipefail`, `$(...)`, or Bash-style redirections directly to the
login shell. `Illegal variable name`, `Unmatched '"'`, or `Ambiguous output
redirect` from that wrapper means the intended command did not run; it is not
a build, package, or service failure.

The host package gates use ripgrep. Verify it before creating a candidate so a
missing search tool is not misclassified as a source or compiler failure:

```bash
command -v rg
```

On a newly prepared `linux-host-builder`, install EPEL and `ripgrep` once if that check
fails; do not reinstall it for every candidate.

For a Rocky-only build, start with the clean PLANK worktree above. Seed its
Host dependencies from the canonical cache. The helper checks each pinned
commit before using a local repository.

```bash
root_worktree="$PLANK_WORK_ROOT/root-candidate"
"$root_worktree/scripts/build/init-product-submodules.sh" \
  "$PLANK_CANONICAL_ROOT" "$root_worktree" apps/host/linux
mkdir -p "$root_worktree/apps/host/linux/cmake-build-ffmpeg-install"
ln -s "$PLANK_HOST_FFMPEG_ROOT" "$root_worktree/apps/host/linux/cmake-build-ffmpeg-install/ffmpeg"
test -z "$(git -C "$root_worktree" status --porcelain)"
```

The Host application and RPM `Version` retain the exact shared product
version. RPM requires a separate `Release` value, so the first package of a
PLANK version uses release `1` (for example,
`plank-host-1.0.0-1.el9.x86_64.rpm`). Increment the RPM release only to
repackage the exact same PLANK source; normal builds advance
`packaging/VERSION` and return the packaging release to `1`. The RPM release is
not displayed as part of the PLANK application version.

```bash
root_worktree="$PLANK_WORK_ROOT/root-candidate"
host_build="$PLANK_WORK_ROOT/host-build-candidate"
host_artifacts="$PLANK_WORK_ROOT/host-artifacts-candidate"
host_tmp="$host_build/tmp"
boost_source="$PLANK_HOST_BOOST_ROOT"

test -z "$(git -C "$root_worktree" status --porcelain)"
test -f "$boost_source/CMakeLists.txt"
rg -Fxq 'project(Boost VERSION 1.92.0 LANGUAGES CXX)' \
  "$boost_source/CMakeLists.txt"
mkdir -p "$host_tmp"
TMPDIR="$host_tmp" \
PLANK_BUILD_JOBS=8 \
PLANK_BOOST_SOURCE_DIR="$boost_source" \
  "$root_worktree/scripts/package/build-host-rpm.sh" "$host_build" "$host_artifacts"

mapfile -t host_rpms < <(
  find "$host_artifacts" -maxdepth 1 -type f \
    -name 'plank-host-*.x86_64.rpm' -print
)
test "${#host_rpms[@]}" -eq 1
host_rpm=${host_rpms[0]}
host_rpm_sha_file="$host_rpm.sha256"
(
  cd "$(dirname "$host_rpm")"
  sha256sum "$(basename "$host_rpm")" > "$(basename "$host_rpm_sha_file")"
  sha256sum --check "$(basename "$host_rpm_sha_file")"
)
```

Do not install the RPM on `linux-host-builder`. Transfer the exact RPM and its SHA-256 to
`hardware-test-host`. For Tangent hardware tests, separately provision ELRepo's
`kmod-usbip` build for the approved kernel using the
[installation instructions](../../../README.md#install-and-connect). Installing
the vendor driver can regenerate each installed kernel's initramfs in turn.
Check that `/boot` has room for a temporary image alongside the largest current
one. After installing the Host RPM there, reload systemd and restart the actual
packaged units. `plank-host-supervisor` is the executable run by
`plank-host.service`; there is no separate
`plank-host-supervisor.service` unit.

```bash
host_rpm=${PLANK_HOST_RPM:?set the transferred RPM path}
host_rpm_sha_file="$host_rpm.sha256"
test -f "$host_rpm" && test -f "$host_rpm_sha_file"
(
  cd "$(dirname "$host_rpm")"
  sha256sum --check "$(basename "$host_rpm_sha_file")"
)
sudo dnf --exclude='kernel*' install -y "$host_rpm"
sudo systemctl daemon-reload
sudo systemctl restart plank-pam-broker.service plank-host.service
systemctl is-active plank-pam-broker.service plank-host.service
```

Do not restart `plank-display-prepare.service` as part of a routine live
package upgrade. It is a boot-layout operation, not a media-worker reload;
leave its hardware qualification to a separately authorized maintenance/boot
test after inspecting the current desktop state. Never restart GDM here.

Use eight jobs as the qualified `linux-host-builder` baseline. Override it only with a
positive measured value and record the result; never compensate for pressure
by reusing a dirty build tree or narrowing the CUDA architecture list.

Do not treat an RPM as valid merely because `rpmbuild` produced it. The
packaging script must pass the runtime, manifest, single-configuration-file,
and Web-UI-absence gates. The binary must not contain the
configuration HTTP server, and the RPM must not contain `/web/` assets or the
legacy `/etc/plank/host.env`. Copy only that gated artifact to
`artifacts/packages/`.

Validate an uninstalled candidate's absolute systemd executable paths against
the RPM manifest and extracted RPM payload, not against a hardware target's
currently installed root. Running `systemd-analyze verify` directly on candidate unit
files still resolves absolute `ExecStart` paths such as
`/usr/libexec/plank/plank-host-supervisor` against hardware-test-host's
live installation. It will therefore report a false missing-command failure
when the new candidate moves a binary that the older installed package does not
contain. The RPM builder's manifest gates are authoritative before install;
also extract with `rpm2cpio | cpio -idm`, require the referenced payload files
to be executable, and compare each unit's `ExecStart` to those exact paths.
Use live-root `systemd-analyze verify`, `systemctl daemon-reload`, and service
status checks only after installing the candidate. A `--root` verification is
valid only with a complete staged OS root, not an RPM-only extraction missing
the base system units and libraries.

The binary build also prints `host_gamepad_absence_gate=pass`. This gate keeps
controller packet dispatch, feedback routing, Linux virtual-gamepad bindings,
controller configuration, and gamepad-specific tests out of the PLANK
Linux host. Do not remove the shared `libvirtualhid` dependency: its keyboard,
mouse, and pen devices are still required. Generic gamepad code retained
inside that third-party dependency and dormant non-Linux upstream backends is
outside the Linux host product path.

The same build prints `host_remote_control_absence_gate=pass` and
`host_touchscreen_absence_gate=pass`. These keep client-controlled physical
display changes, remote application cancellation, generic direct-touch packet
routing, virtual touchscreen creation, and the obsolete combined pen/touch
configuration out of the Linux product. The normalized pen-tablet fallback
and raw-HID Wacom forwarding remain required; physical Wacom touch interfaces
forwarded within the raw HID device are not generic direct-touchscreen input.

The build also prints `host_raw_hid_fallback_exclusion_gate=pass`. This keeps
the normalized pen-tablet fallback mutually exclusive with an attached exact
raw-HID Wacom group. Raw focus/transport suspension retains exact ownership;
explicit detach or failed raw attachment restores the fallback. This gate is
model-independent and must not be replaced with Wacom product-ID, geometry, or
margin-value tables.

The build also prints `host_wake_on_lan_absence_gate=pass` and
`host_pc_color_range_gate=pass`. The first keeps host MAC lookup and serverinfo
MAC publication out of the product. The second requires FFmpeg's public
`"pc"`/`"tv"` name mapping and `PC`/`TV` log terminology. Internally FFmpeg
still represents `"pc"` with the historical `AVCOL_RANGE_JPEG` enum; do not
confuse that enum name with the administrator-facing value or log text.

The build also prints `host_upnp_absence_gate=pass` and
`host_rpm_upnp_absence_gate=pass`. PLANK has no
UPnP/NAT-traversal product path: the inherited router discovery, IPv4 port
mapping, IPv6 pinhole, configuration/CLI toggles, and miniupnpc dependency are
removed. The RPM gate additionally checks generated requirements, payload
paths, and the host ELF linkage. Routing and firewall policy are
administrator-managed; do not restore the dormant Sunshine implementation or
merely hide its preference.

The Host consumes the parent wire constants and input structures. The
`host_protocol_headers_only_gate` checks their license and declarations and compiles
them as C and C++. Client media lifecycle and decoder APIs belong to the Client's
`streaming-core/src/plank_client_stream.h`. The Host checks still reject retired
GameStream networking and ENet dependencies.

The build also prints `host_auth_group_absence_gate=pass`. The branded PAM
service is `/etc/pam.d/plank-host`; the broker defaults
`security.allow_root_login` to false and delegates account authorization to the
host's PAM/SSSD policy, including FreeIPA HBAC. Enabling root does not bypass
active-desktop ownership. The root supervisor is the broker's only connector;
the media worker obtains connected sockets through its private inherited
descriptor channel rather than opening the broker path. Keep the broker
directory/socket and TLS private key remain `root:root` with modes
`0700`/`0600`. Do not restore the obsolete service-access group, sysusers
payload, or an application-specific human-user allowlist.

Host privilege-separation candidates also require the standalone
`pam-broker-channel-test`. Its regular run tests malformed and truncated
messages, descriptor cleanup, close-on-exec and peer rejection. On the hardware
target, a root invocation additionally forks a `nobody` child with no
supplementary groups and no-new-privileges, then proves the connected descriptor
works after dropping identity. It uses synthetic sockets only, never real PAM
credentials or a production broker. A reported root-probe skip is not a passed
privilege-drop test. PAM descriptor delegation is only the first stage; do not
describe the Host worker as unprivileged until runtime UID/capability and all
remaining resource gates pass.

Validate the PAM CMake suite with `RelWithDebInfo`, matching the package gate,
not only Debug or sanitizer builds. GCC 14's optimized bounds/uninitialized
diagnostics can expose issues that Debug does not compile-diagnose; keep
`-Werror` enabled and fix the source/test rather than weakening the gate.

The `host_x11_worker_exit_gate=pass` preflight exercises the fatal Xlib I/O
callback in a child thread, verifying immediate worker exit without C++/NVIDIA
exit handlers, descriptor closure and parent survival. This does not replace
live desktop logout qualification: verify that the supervisor starts a fresh
worker without the ten-second shutdown watchdog, closes PAM sessions and
restores display/input ownership. A fatal X connection is not an ordinary X
protocol error or a normal stream disconnect; those retain normal cleanup.

The `host_worker_control_eof_gate=pass` preflight uses real local record sockets
to verify idle reads, oversized-record rejection, final queued records, EOF
and permanent errors. EOF must retire the descriptor instead of generating
malformed-message logs or spinning in poll. Live logout must still reap the
worker and recover the display lease, without false malformed-request output.

The `host_encoder_probe_order_gate=pass` source gate requires codec/backend
eligibility checks before capture acquisition, while retaining actual supported
profile test encodes. It is not hardware qualification: compare advertised
profile support and real startup probe results on the NVIDIA target, and time
GDM-to-desktop login separately from logout. Do not skip exact-format validation
or reuse graphics handles across X-server generations to shorten startup.

The build also prints `host_wacom_udev_identity_gate=pass` and the RPM prints
`host_rpm_wacom_udev_identity_gate=pass`. The host rule is named
`70-plank-host-wacom.rules`, distinct from the client capture rule.
It grants active-session access to mirrored Wacom input/hidraw interfaces and
to `/dev/uhid`; do not restore the ambiguous pre-`.170` filename or merge the
host and client rule payloads.

Client lifecycle candidates require the `desktopstage` Qt tests and
`tests/packaging/test-client-reconnect-status.py`, both run by the Client
package preflight. They check authenticated greeter interpretation, video-
silence boundaries, certificate-pinned worker replacement, duplicate reconnect
requests, and frame-independent local status presentation. For live acceptance,
verify both login and logout with matching Host/Client packages: record last
old-worker video, replacement Host readiness, replacement detection and first
new frame. A normal network timeout or same-worker response must not trigger
early teardown. HTTPS worker probes carry no credentials, never run during
normal video flow and must not shorten the configured Wait/Disconnect policy.
These unit/source gates do not substitute for the user's visual test.

The build also prints `host_fixed_desktop_reservation_gate=pass` and
`host_rpm_fixed_desktop_gate=pass`. PLANK has one internal,
process-less Desktop identity with stable GameStream application ID
`881448767`; it does not load an application catalog. Do not restore
`apps.json`, `file_apps`, per-application or global preparation commands,
Steam/Low-Res launch entries, mutable box art, an application-art HTTP
endpoint, or the Linux arbitrary-command launcher. Launch/resume state remains
an in-memory Desktop reservation with display restoration. Its cleanup must not
destroy retained input devices: those belong to the desktop worker's input
subsystem and survive normal disconnect/reconnect and authorized takeover.
Session join still releases held input. Worker shutdown and genuine tablet
detach/failure retain their explicit cleanup/recovery paths.

The build also prints `host_legacy_http_surface_absence_gate=pass` and
`host_secure_credential_write_gate=pass`. The host has no remote-file
downloader and therefore no libcurl dependency. First-run TLS credentials are
created only at their configured private location; private keys are opened
with symlink rejection and mode `0600` from creation rather than being written
with broad process defaults and tightened afterward. Do not restore the former
shared-temporary credential path.

The build also prints `host_legacy_x11_capture_absence_gate=pass`. This keeps
Sunshine's dormant generic `XGetImage` and generic MIT-SHM framebuffer readers
out of the first-party host, including their former world-accessible SysV SHM
mode and silent configured-source X11 fallback. Do not interpret this as
removing X11 support. XRandR discovery, XFixes cursor transport and Native
X11 depth-30 capture remain. The XShm backend must keep its
owner-restricted `0600` segment, checked XCB attach, and immediate
`IPC_RMID`; Linux CUDA startup probes must select NvFBC explicitly.
The Native X11 bookmark uses NVENC HEVC 10-bit 4:4:4. Verify that the Host
FFmpeg configuration disables libx264 and its archive is absent. The Host
continues to qualify the GPU path independently from the Client H.264 decoder.

When `BUILD_TESTS=ON`, Sunshine currently builds `tests/test_sunshine` but does
not register it with CTest. `ctest` therefore reports `No tests were found`.
Run the binary directly. linux-host-builder has no GPU or `/dev/uhid`: exclude the two
CUDA execution tests there and accept the raw-HID endpoint tests only as
explicit skips. Run the CUDA tests on hardware-test-host as part of hardware qualification.
Other hardware-dependent audio/input/video fixtures can report platform
initialization failures over a non-graphical build shell; record those
separately and run this build-only-safe focused set:

```bash
ffmpeg_dir=$(sed -n \
  's/^FFMPEG_PREPARED_BINARIES:[^=]*=//p' \
  "$host_build/CMakeCache.txt")
test -f "$ffmpeg_dir/include/libavutil/pixfmt.h"
test -f "$ffmpeg_dir/lib/libavcodec.a"
package_version=$(<"$root_worktree/packaging/VERSION")
host_source_commit=$(git -C "$root_worktree/apps/host/linux" rev-parse HEAD)
env \
  BRANCH=plank-package \
  BUILD_VERSION="$package_version" \
  COMMIT="$host_source_commit" \
  cmake -S "$root_worktree/apps/host/linux" -B "$host_build" \
    -DFFMPEG_PREPARED_BINARIES="$ffmpeg_dir" \
    -DBUILD_TESTS=ON
cmake --build "$host_build" --parallel 8 --target test_sunshine

(
  cd "$root_worktree/apps/host/linux"
  build_only_filter='VideoColorspaceTest.*:InputConfigDefaults.*:'
  build_only_filter+='InputRetainedSessionTest.*:RawHidTablet.*:RawHidContactIo.*:'
  build_only_filter+='ConfigConsistencyTest.*-'
  build_only_filter+='VideoColorspaceTest.IdentityGbrCudaKernelProducesExact8BitPlanes:'
  build_only_filter+='VideoColorspaceTest.IdentityGbrCudaKernelProducesExact10BitPlanes'
  "$host_build/tests/test_sunshine" --gtest_color=no \
    --gtest_filter="$build_only_filter"
)
```

Run the binary from the Host source directory as shown. The configuration
consistency fixtures intentionally inspect `src/config.cpp` by repository-
relative path; launching the binary from another directory produces a false
empty-runtime failure with `Missing file: src/config.cpp`.

On hardware-test-host, run the two excluded tests from the exact same candidate build:

```bash
(
  cd "$root_worktree/apps/host/linux"
  cuda_filter='VideoColorspaceTest.IdentityGbrCudaKernelProducesExact8BitPlanes:'
  cuda_filter+='VideoColorspaceTest.IdentityGbrCudaKernelProducesExact10BitPlanes'
  "$host_build/tests/test_sunshine" --gtest_color=no \
    --gtest_filter="$cuda_filter"
)
```

### Linux Host hardware qualification

The Host-only worker initializes the external dependencies used to build the RPM.
Run its focused binary tests there. Run mixed-tree and hardware tests on `hardware-test-host` from a complete,
clean checkout at the exact root commit used by `linux-host-builder`.
The cross-tree protocol tests validate the shared protocol constants, wire structures, and Client packet-loss window.
Pull a pushed commit or seed verified dependency-first bundles; do not copy a
source archive and do not compile the RPM on `hardware-test-host`. Keep the qualification
build directory on `hardware-test-host` local storage:

```bash
qualification_root=${PLANK_QUALIFICATION_ROOT:?set the exact clean root worktree}
qualification_build=/tmp/plank-root-qualification
qualification_report=/tmp/plank-host-qualification-report.md
nvfbc_include="$PLANK_NVFBC_SDK_ROOT/NvFBC/inc"

test -f "$nvfbc_include/NvFBC.h"
cmake -S "$qualification_root" -B "$qualification_build" \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DNVFBC_INCLUDE_DIR="$nvfbc_include"
cmake --build "$qualification_build" --parallel 8
ctest --test-dir "$qualification_build" --output-on-failure
(
  cd "$qualification_root"
  PLANK_BUILD_DIR="$qualification_build" \
    ./scripts/test/run-host-qualification.sh "$qualification_report"
)
```

The report covers NvFBC X11-to-CUDA capture without Xorg changes, KMS
inventory and a real 2160p60 HEVC Rext 10-bit 4:4:4 NVENC encode. Label
NvFBC `8-bit-source/up-converted`. Qualify native 10-bit capture separately.
Record any unavailable checks.

The qualification probes require the retained NVIDIA Capture SDK 9 header at
that exact path. Do not point them at
`apps/host/linux/third-party/nvfbc/NvFBC.h`: that inherited NvFBC 1.7 header
lacks the X11-backend and cursor-composition fields used by the current probes.
A compile failure mentioning missing `eBackend`, `NVFBC_BACKEND_X11`, or
`bCursorComposited` is an SDK-input mismatch, not a PLANK source or
package failure.

The root CMake configuration checks these client inputs up front and emits a
specific fatal error when the wrong source tree is used. Do not work around
that guard by recursively initializing the client inside a host candidate.

Reconfigure the already-gated production build as shown so its compilers,
feature flags, Boost source, and exact candidate FFmpeg link remain in the
CMake cache. Do not substitute a guessed `third-party/ffmpeg-*` path: the host
candidate's retained FFmpeg input is the linked
`cmake-build-ffmpeg-install/ffmpeg` tree, and a wrong directory can be
accepted at configure time but fail later when test-only targets compile.

The Codecov Vite plugin may emit three `400 - Bad Request` telemetry retries on
a local build. If Vite subsequently says `built`, the web target completes, and
all package gates pass, classify that message as non-build telemetry noise.

After an accepted Host package and its qualification evidence have been copied
to their retained locations, retire the exact Host candidate.

```bash
root_worktree="$PLANK_WORK_ROOT/root-candidate"
git -C "$root_worktree" submodule deinit -- apps/host/linux
git -C "$PLANK_CANONICAL_ROOT" worktree remove --force "$root_worktree"
git -C "$PLANK_CANONICAL_ROOT" worktree prune

for candidate_path in \
  "$PLANK_WORK_ROOT/host-build-candidate" \
  "$PLANK_WORK_ROOT/host-artifacts-candidate" \
  "$PLANK_WORK_ROOT/host-candidate.bundle"; do
  case $candidate_path in
    "$PLANK_WORK_ROOT"/*) ;;
    *) echo "refusing cleanup outside PLANK_WORK_ROOT" >&2; exit 1 ;;
  esac
  if [[ -e $candidate_path ]]; then
    find "$candidate_path" -depth -delete
  fi
done
```

Remove exact candidate-specific sidecars and logs by the same guarded pattern.
Never remove the canonical clone, prepared dependencies, accepted packages, or
retained qualification reports during candidate cleanup.

## Release recording

### Update the plain-text history

Before tagging a GitHub release, add its entry at the top of
[CHANGELOG.txt](../../../CHANGELOG.txt). Read the previous release, the
intervening Client notes and the versioned release notes. Include the
changes users will see, important upgrade requirements and any known
compatibility break. Keep test builds, routine rebuilds and individual
TestFlight uploads out of this file.

Use the exact version from `packaging/VERSION`, including any leading zeros,
and the release date in Pacific time. Follow the existing plain-text layout.
Put each change under Client, Host or a relevant product heading. Indent
the summary four spaces and wrap long sentences at about 76 columns.
Leave out empty sections, Markdown markup, hashes and build logs.

Run the release check from the root of a checkout with the release tags.

```bash
git fetch --tags --no-recurse-submodules origin
python3 scripts/test/check-release-changelog.py
```

Commit the file with the release preparation so the tagged source includes
the same history as the download. CI checks known releases independently of
the current development version. The command above also requires the new
version to be the first entry.

### Prepare the release notes

For every GitHub release from 1.5.03 onward, start the versioned release notes
from the [release template](../../releases/template.md). It includes the Rocky
Host install command with the release's exact RPM filename. Starting with 1.6.7
the ELRepo signing keys, repository setup and driver install belong in the
optional Tangent section. From the repository root, run

```bash
version=$(cat packaging/VERSION)
notes="docs/releases/$version.md"
(
  set -o noclobber
  sed "s/@VERSION@/$version/g" docs/releases/template.md > "$notes"
)
```

If the file already exists, keep its release notes and copy in the rendered
Rocky Host section. Add the release highlights and verification results as
usual. Commit the finished file and pass `--notes-file "$notes"` to
`gh release create`. If publishing through the GitHub website, paste that
file into the release description so the commands appear on the release page.

### Verify the downloads

Include `CHANGELOG.txt` as a standalone download alongside the installers,
manifest and checksums. Add its SHA-256 to the public `SHA256SUMS` before
recording the signed checksums. Keep the installer manifest limited to
installers. Check the template's plain-text link against the tag.

For the draft, download the file to a new empty directory and compare it
byte for byte with the tagged copy. Repeat after publication. Verify all
other downloads and record the published asset hashes in the handoff.

```bash
version=$(cat packaging/VERSION)
check_dir=$(mktemp -d)
gh release download "v$version" --pattern CHANGELOG.txt --dir "$check_dir"
git show "v$version:CHANGELOG.txt" > "$check_dir/tagged.txt"
cmp "$check_dir/tagged.txt" "$check_dir/CHANGELOG.txt"
```

### Desktop Client version dialog

Keep the Client's bundled `apps/client/app/res/changelog.md` current. Use short,
plain-language bullets under separate Client and Host headings for each version;
omit empty sections. The current candidate's notes may use "This build" until
the release version is final. When releasing, name that section with the final
version and preserve prior release summaries. These are user-facing highlights,
not a Git log or a validation report. Do not list unmerged fixes or promise
unqualified hardware support. The version-button dialog uses this bundled file
offline; both Client build gates exercise its modal, keyboard and scrolling UI.

### Local Mac signing

Follow [Signed Mac installers](local-apple.md#signed-mac-installers).
Use only a trusted checkout of a reviewed commit. After the owner opts in,
the dispatcher uses a restricted SSH key to start a one-shot launchd job
in the logged-in Mac build user's graphical session. The job signs and
notarizes without prompts, sudo or a permanent service. Keep identities
and configuration outside Git. Never pass passwords or private keys in
arguments, environment variables, transfers or logs.

Before releasing a Host PKG, run `bash scripts/ci/dispatch.sh macos-host`
from the clean, pushed release revision if no matching result exists.
Record the successful
[full unsigned hosted Host run](github-builds.md#macos-267-host-build)
for the exact source SHA and deployment target. Verify the isolated
installer filesystem fixture, cross-user HTTPS handoff and its negative
control. These three privileged tests run on the hosted worker. All other
Host build and package checks, including the unprivileged installer
fixtures, must pass locally.

In the [Mac disconnect fixture](../../../tests/auth/macos-display-lease.py),
the receiver can exit before display restoration finishes. Wait up to three
seconds for the provider's `macos_display_released` event before comparing
authenticated snapshots. Check both restored dimensions and retain the
repeated read.

A previous build returned `errSecInternalComponent` when signing in a
different session from the Keychain unlock. If this happens, check the
build user's graphical session and private configuration before retrying
in a new output directory. Keep the failed diagnostics private. Do not
change the certificate, key access policy, TCC grants or global Keychain
timeout to work around it.

Require signature verification, accepted notarization, a validated stapled
ticket and Gatekeeper approval. Match each PKG to its source commit, branch,
version, architecture, minimum OS, size and final SHA-256. Verify
`SHA256SUMS` in the [versioned catalog](#package-catalog-and-source-layout).
For each standard desktop product, qualify the identical signed package on
26.7 and 27 before reporting installed acceptance.

Record exact root and recursive-submodule commits, bundle hashes, relative
artifact paths, package size and SHA-256, toolchain versions and every passed
or failed gate in `HANDOFF.md`. Keep machine-specific paths in private
notes. Push dependency repositories before parent gitlinks and create release
tags only after the final package gates pass.
