# GitHub-hosted builds

`Hosted builds` compiles the four desktop products from clean Git worktrees.
Linux packages run here on pull requests and manual dispatch. Ordinary Linux
builds use the [dedicated Builder](local-linux.md). Pushes still select the
affected Apple products and run repository checks. Dependabot changes
run through pull requests, avoiding a second product build on the bot branch.
Privacy checks still cover pushes. For new branches the selector looks for a
merge base with the remote default branch. Renames count as removal and
addition. Shared protocol, version, unknown inputs and missing history
select all four products. The [selector](../../../scripts/ci/affected-products.py)
maps shared Client controls to both desktop Clients, platform backends to
their own Client and compiled configuration to its consumers.

Each automatic product can supersede a previous build of that same product
on that ref. Documentation and policy-only pushes leave pending builds
running. Each manual dispatch is independent. Use `product=all` for all four
products with unsigned Mac builds. For installable Mac candidates, follow
[Signed Mac candidates](#signed-mac-candidates) for each requested product.

When a small edit takes longer than expected, check the policy log's comparison
range and product selection first. The job summary lists verified dependency
restores and time spent in bootstrap and qualification. The Ubuntu summary
also breaks out Qt tests, compilation and launcher checks. Job start times
show delays waiting for an available runner. Use the
[December timing baseline](../reviews/build-time-review.md) for comparison.

No self-hosted machine,
deployment credential, private repository or signing secret is available to
these jobs. Actions are pinned to commit IDs and receive read-only permissions.

### Fast development builds

For repeated edits, use a scratch branch named `dev-<topic>`, such as
`dev-toolbar`. Pushing to that branch compiles affected Mac products
and runs focused checks. Use the dedicated Builder for Linux edits. Open a pull request or dispatch a normal build on
the same commit for full validation. Ordinary branches keep their usual
builds.

For a single product on an existing feature branch, push the commit and run
one of these commands from a clean checkout.

```bash
bash scripts/ci/dispatch.sh linux-client false --development
bash scripts/ci/dispatch.sh linux-host false --development
bash scripts/ci/dispatch.sh macos-client false --development
bash scripts/ci/dispatch.sh macos-host false --development
```

The same option appears in **Hosted builds → Run workflow**. Choose one
desktop product and enable **development**. An ordinary manual dispatch
defaults to full qualification even on a `dev-` branch.

| Product | Examples of checks in a development build |
| --- | --- |
| Ubuntu Client | Qt application link, offscreen startup, bookmarks, trust policy and display layout |
| Rocky Host | Native10 fixtures, PAM isolation, Host and helper links, runtime checks |
| Mac Client | Qt session controls, audio, bookmark layout, decoder policy and deployment target |
| Mac Host | Transport, account verification, display layout, input and app assembly |

Development builds restore verified dependencies and compiler objects. They
save no cache snapshots and publish no installers. The job summary identifies
the reduced scope. Performance, fault injection, sanitizer, compositor and
packaging coverage varies by product. Require the full workflow before
distribution. The development option is unavailable on main, release branches,
tags, pull requests, clean bootstraps, signed jobs and the Mac 27.0 comparison.
The separate native Apple and relay workflows are unchanged.

When reviewing an Actions dependency update, update the exact reviewed hashes
in `tests/ci/test_context.py` and `tests/ci/test_dependency_cache.py` alongside
the workflow pins and version comments. Verify upstream runtime/input changes
and run all four platform jobs. Do not remove pin assertions or weaken
credential/cache restrictions just to accept a Dependabot update.

| Product | Environment | Result |
| --- | --- | --- |
| Linux Host | Pinned Rocky 9.7 container on Ubuntu runner | RPM and provenance catalog |
| Linux Client | Ubuntu 26.04, Qt 6.10.2 | DEB and provenance catalog |
| macOS Host | `xcode-27`, arm64, SDK/OS 27+ | Unsigned compile and portable tests |
| macOS Client | `xcode-27`, arm64, SDK/OS 27+; deployment minimum 26.7 | One unsigned developer build for macOS 26.7+ |

Runner labels are not substitutes for version checks. Unsupported OS, Qt or
SDK versions stop the build. The Rocky repositories are fixed to the 9.7 vault;
CUDA compilation retains the existing complete architecture set. Runtime GPU
drivers are not installed. `scripts/ci/` creates the path contract, bootstraps
pinned dependencies, then invokes the normal build/package scripts. Existing
patch, payload, version and clean-source gates remain mandatory.

The Apple Silicon Host and Client share a 26.7 deployment minimum. The Mac
Client dependency receipts include that target. Hosted SDK 27 builds verify
the package, and installed 26.7 and 27 sessions qualify the product.

The policy job keeps full Git history for change detection and checks the
repository layout, documentation links and literal build script references
without initializing submodules. The privacy workflow also keeps full
history. Documentation-only changes skip the separate X11 clipboard job.

Product jobs check out the selected revision at depth one. Before restoring
libraries, Rocky fetches FFmpeg, NV codec headers, Simple-Web-Server,
lizardbyte-common and the Host's GoogleTest pin. Clean bootstraps use the
same five sources. Vulkan pin or test changes select the dedicated Vulkan
job, which fetches the headers, loader and GoogleTest. GoogleTest changes
select both Rocky and Vulkan. The desktop Clients need no submodules. A full
recursive checkout is still required to verify every upstream pin.

Linux package artifacts expire after seven days and do not publish releases.
Before building the RPM, the [Linux Host input job](../../../scripts/ci/test-linux-host-input.sh)
compiles focused fixtures with the candidate sources and prepared dependencies.
It runs the virtual HID tests, repeats the input recovery and Host core suites
25 times in shuffled order, then checks audio recovery. The fixtures avoid a
second build of the CUDA media worker. Mouse and tablet disconnect/reconnect
checks still require installed hardware.

The isolated audio gate starts a temporary PulseAudio daemon, stalls it with
SIGSTOP, and verifies capture cancellation, bounded cleanup and reconnection.
It neither attaches to an installed user's audio server nor proves live audio
quality on hardware.

Feature builds retain their branch-qualified visible and package versions.
These jobs do not install products or perform live display, audio, input,
network-loss or hardware-decoder qualification. Existing hardware gates and
local builders remain available until hosted builds are qualified.

The Hosted builds workflow accepts `product=dependency-tests` with
`dependency_scope=all`, `transport` or `vulkan`. Select `transport` for isolated
QUIC window/ACK-delay and native KyProto loss tests without rebuilding application
or FFmpeg dependencies. The test-only Rust cache separates OS, architecture,
toolchain and Cargo manifests and locks. Changes to Rust sources or the
embedded protocol vectors can reuse compatible intermediate objects.
The Linux job runs the vendor datagram tests in the same Cargo target
directory before saving. These loopback measurements do not replace an
installed WAN/session comparison. The transport group runs natively on Ubuntu
and the SDK27 Mac worker; labelling a second Linux invocation as a Mac test is
not platform qualification. The credential-free Mac job also exports its exact
loopback-test executable and a source/hash manifest, even if a later test fails.
That diagnostic artifact is not an installable product. It permits comparison
on an authorized development Mac without compiling there or restarting its Host.
It uses the Mac Host's `sender-timing` shipping feature selection. The operator
assigned the strict Mac performance gate to that hardware: both accepted main
and the candidate intermittently failed the hosted timing test. Hosted Mac
checks remain mandatory for correctness/lifecycle, while Linux also retains its
hosted performance matrices. Do not report package creation as Mac performance
acceptance; retain the exact exported executable's three-run hardware result.
Dispatch through `build.yml` to bind qualification to an explicit source commit:

```bash
gh workflow run build.yml --ref "$(git branch --show-current)" \
  -f product=dependency-tests -f dependency_scope=transport \
  -f source_sha="$(git rev-parse HEAD)"
```

## Fast Native10 iteration and Linux Host compiler reuse

For a capture-buffer experiment, dispatch the committed source with
`bash scripts/ci/dispatch.sh linux-native10-tests false`. It uses the qualified
Rocky/GCC toolchain, initializes only the necessary Host/header sources, runs
normal/sanitized production-code fixtures and checks package-version freshness.
Its artifact contains small GPU probes, source commits and checksums. It does
not build FFmpeg, Boost, Rust or an RPM and never runs a GPU test on the hosted
worker. Run the exact probe on authorized hardware, then dispatch the full
`linux-host` job when an installable candidate is needed.

The full Host job uses a separate compiler-output cache for C/C++, NVCC and
eligible Rust compilations. Checksum-pinned sccache 0.19.0 lives only in job
scratch. CMake/Cargo retain qualified compiler selection and the full CUDA
architecture set. Per-object compiler/source/header/flag keys validate reuse;
clean source/build directories, final linking and all tests still run. Runtime
version metadata affects only the two source files that consume it.

The Host cache is bounded at 2 GiB. Only successful trusted jobs save snapshots;
PRs can read their permitted branch/default-branch cache scope but cannot publish
a trusted snapshot. No build tree, installed payload or signing material is
cached. `--clean-bootstrap` disables compiler and dependency reuse.

The fast job passed in 50 seconds on its worker (13 seconds of component work),
with probe binaries identical to the hardware-tested pair. Host source checkout
uses the exact external dependency revisions from the root index.
Cold/warm qualification passed on `host-build-iteration`: full worker duration
15m58s to 6m43s; build/test/package step 11m52s to 3m07s. Both ran every candidate
gate and produced identical Host binary digests. Warm reuse included 339 C/C++,
151 Rust and six NVCC hits. These are measured results for this source, not a
fixed build-time guarantee; fresh linking, tests and worker setup still take time.
See [the implementation and validation plan](../plans/host-build-iteration.plan).

## Local downloads and cleanup

Use one task-specific staging directory under `build/` when downloading hosted
artifacts. Verify the original manifest and SHA-256, then collect packages with
`scripts/package/collect-package.py` into the versioned catalog and retain test
reports under `artifacts/qualification/`. Once verified, remove that exact
staging directory; do not leave duplicate installers or extracted payloads in
multiple download folders.

`build/worktrees/` is for active source worktrees, not a permanent archive of
reviews. Before retiring one, check its root and nested repositories for loose
edits and unpublished commits. Preserve unfinished native Apple work. Keep
private recovery copies outside Git, and never delete canonical Git metadata,
prepared dependencies, accepted package catalogs or qualification reports as
part of scratch cleanup.

## Ubuntu Qt Client qualification

For a visual review of the session controls, run `bash scripts/ci/dispatch.sh client-ui-preview false`.
The Ubuntu runner renders the production Qt scene using sample telemetry and the session test fixture.
Its `client-ui-preview-<run>-<attempt>` artifact contains full-window images, actual-size toolbar
crops for each dock, Video Details, and both sizes of Performance statistics. Installer builds and
hardware acceptance use the normal product jobs.

Hosted Ubuntu jobs use [an APT configuration](../../../scripts/ci/ubuntu-apt.conf)
per command. They use the runner's `ubuntu.sources` mirrors and signing keys.
This keeps third-party feeds outside dependency resolution and leaves the
machine's APT configuration intact. An Ubuntu index failure stops the job.

The disposable Ubuntu job sets `SYSTEMD_OFFLINE=1` only while installing the
compositor test packages. This avoids reloading the runner's system bus.
The GNOME tests at 100% and 125% run together with separate buses, runtime
directories, settings and reports. Both must pass. Look under `wayland-125/`
for the scaled captures. The two-screen and launcher checks run separately.
The five offscreen launcher layouts run in pairs with isolated profiles.
The DEB builder owns the ordinary Wacom, identity and hardware-format
fixtures. Instrumented tests still run independently. The Wayland toolbar
test waits for rendered icons when entering and leaving fullscreen. A change
in window size alone cannot confirm that Qt has drawn the new icons.

Qt is the ordinary Ubuntu Client from 1.2.00. The `linux-client` job runs on
push/PR and through `bash scripts/ci/dispatch.sh linux-client false` from a
clean, pushed main or feature branch. It uses the verified Client dependency
caches/bootstrap, then runs package-upgrade fixtures, normal/sanitized component
tests and a private headless GNOME compositor at 100% and forced 125% scale.
It also checks selected-output retention on two differently sized virtual
monitors. Fullscreen startup and normal content-size restoration must pass
without treating a requested window state as proof of completed native sizing.

Toolbar tests and the standalone probe select the real launcher's Material
Dark/Dense style. Keep explicit content-size, rendered-glyph, idle/hover/press
and invisible-hit-target checks at both scales. The Linux raw-HID Wacom adapter
runs with wrapped device I/O normally and under ASan/UBSan/leak checks.
Evidence is in `wacom.log` and `wacom-asan.log`; coverage includes USB
renumbering, partial enumeration, pen evdev readiness, I/O loss and reconnects.
See the release runbook's fortified-I/O and stale-preflight failure signatures
before retrying a failed job; do not skip those gates.

The job builds one complete Client with all ordinary preflight checks, requires
native PipeWire playback and no SDL linkage, and checks three real
launcher/shutdown cycles. It packages
that exact binary under `plank-client`, validates source/linkage and package
identity, and collects it in the normal mainline or candidate catalog.
Existing bookmarks, trust, policy and logs keep their ordinary PLANK locations.
The old independently installable `plank-client-qt` test app is retired.

Software Vulkan/GL and private PipeWire null-sink tests do not qualify Intel
VA-API decoding, physical input, audible playback, A/V sync or live performance.
Do not use the retained Ubuntu VM as a fallback builder. No product is installed
on the hosted builder; package-upgrade fixtures use disposable synthetic roots.

## Signed Mac candidates

An installable macOS desktop candidate includes a signed, notarized and
stapled PKG for each requested product. A full candidate set includes both
the Host and Client. Use the protected GitHub-hosted workflow before merging
the candidate. Routine push, pull request and development checks stay unsigned.

1. From a clean checkout, confirm the exact local and remote branch SHA,
   check existing runs and review the source, dependencies and workflow.
   Use only a trusted, reviewed branch in this repository. Keep the branch
   at that revision while dispatching. Never grant access to a fork, PR
   ref, tag or wildcard.
2. From the maintainer's workstation, record the existing deployment branch
   rules for `macos-signing`. The standing rule permits `main`. Temporarily
   add the exact candidate branch and retain the new rule ID for cleanup.
   Keep environment administration outside Actions and leave
   `vision-testflight` unchanged.
3. Run `bash scripts/ci/dispatch.sh macos-client true` for the desktop Client
   or `bash scripts/ci/dispatch.sh macos-host true` for the Host. For both,
   dispatch each once at the same SHA. Confirm the workflow run IDs, branch
   and source SHA. Keep the checkout and branch unchanged until admission.
4. As soon as each requested `macos-signed` job has started on a runner,
   remove the rule created for this batch. Use exit and interruption cleanup
   so a failed dispatch, cancellation or timeout also removes that rule.
   Verify the original rules are intact and the temporary rule is gone.
   If access cannot be restored, report the exact branch and rule immediately.
5. Check the signing job, notarization result, stapled ticket, Gatekeeper
   assessment and signing cleanup. Download each signed artifact. Match the
   package manifest, source SHA, branch, version, target OS and SHA-256,
   then [collect the package](release-build-runbook.md#package-catalog-and-source-layout)
   under `artifacts/packages/candidates/<version>-<branch>/macos/`. Verify
   `SHA256SUMS` and record the run, checksum and remaining hardware tests in
   `HANDOFF.md`.

For release packages, build again from `main`. Installation, publication
and TestFlight delivery require separate requests.

## macOS distribution credentials

Ordinary CI intentionally has no Apple credentials. Its unsigned results are
not end-user installers. Signed, notarized PKG publication requires a
separate branch-restricted release environment with Developer ID
Application and Installer certificates/private keys and notarization authority.
Do not copy a developer's entire keychain or reuse personal GitHub credentials.
Do not weaken existing signing/notarization gates to make an unsigned CI job
produce a release. Credential provisioning and release automation are a
separate gate.

Maintainers dispatch `build.yml` with `signed=true` once per Mac product.
The protected `macos-signing` environment permits `main` between candidate
builds. [Candidate signing](#signed-mac-candidates) uses a temporary
exact-branch rule. Public pushes and pull requests run unsigned checks.

Environment secrets (never repository files):

- `PLANK_DEVELOPER_ID_APPLICATION_P12`, `PLANK_DEVELOPER_ID_INSTALLER_P12`:
  base64-encoded encrypted exports including the matching private keys.
- `PLANK_DEVELOPER_ID_APPLICATION_PASSWORD`,
  `PLANK_DEVELOPER_ID_INSTALLER_PASSWORD`: the respective export passwords.
- `PLANK_MACOS_HOST_PROVISION_PROFILE`: base64 Developer ID provisioning profile
  for `la.instinctual.PLANK.Host`, authorizing system-extension installation and
  the selected application signing identity. Required only for signed Host
  builds; the earlier camera probe profile cannot be reused.
- `PLANK_APPLE_ID`, `PLANK_APPLE_APP_PASSWORD`: notarization account and its
  Apple app-specific password, not its ordinary login password.

Set environment variable `PLANK_MACOS_TEAM_ID` to the Developer Team ID.
Certificate type, private-key presence and team are validated on the runner.
Keep Developer ID distinct from Apple Development and Mac App Store identities.

For the Host camera, an Account Holder or Admin must enable **System Extension**
on the explicit App ID `la.instinctual.PLANK.Host` in Apple Developer's
Certificates, Identifiers & Profiles. Create a **Developer ID** provisioning
profile for that App ID using the existing Developer ID Application certificate
used by the signing job. Download the profile outside the checkout and provide
its base64 contents through `PLANK_MACOS_HOST_PROVISION_PROFILE` in the protected
environment. The package gate verifies the exact app/team, signing certificate,
expiration and `com.apple.developer.system-extension.install = true` before
embedding the profile. The probe's App ID/profile does not authorize the Host.
See [Apple's capability setup](https://developer.apple.com/help/account/identifiers/enable-app-capabilities/).
The build uses a Team-ID-prefixed macOS app group, which does not need separate
portal registration; its entitlement is added to the signed Host and extension.
See [Apple's app-group formats](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.application-groups).

This provisioning step does not replace notarization credentials or the Mac's
extension activation approval. The installed Host exposes explicit camera
enable/disable actions; signing a package does not activate the extension.

After a clean committed/pushed source is qualified, request signing with
`bash scripts/ci/dispatch.sh macos-host true` (or `macos-client true`). The job
starts without a separate approval prompt on an allowed branch. Only its
signing step receives secrets. Separate credential-free steps bootstrap and
save verified dependencies first. The signing helper checks secret presence and
removes secrets from child environments, then imports into a temporary 0700 runner
directory/keychain with narrowly allowed Apple signing tools, and stores
notarization credentials in that keychain. It restores the prior search list
and deletes temporary material on completion/failure; an always-run cleanup step
also handles interruption. Only the gated package catalog is uploaded, never
signing scratch, keys or keychains. Artifacts expire in seven days; this does
not publish a release or install on any machine.

This isolated-runner automation uses GitHub's per-step secret environment and
Apple CLI password arguments during import/profile setup. They are not echoed;
tool output/exception arguments are suppressed at that boundary. They may be
visible to another process under the same runner account, which is why this is
restricted to disposable GitHub-hosted machines running approved source, never
an operator's Mac, shared runner or public PR. Local interactive keychain rules
remain unchanged. See [GitHub's signing guidance](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications).

### Proposed main protection — not enabled

The October 31 discussion recommended protecting `main`, which currently has no
branch protection or repository rulesets. This is a proposal awaiting operator
authorization, not a description of enforced settings.

- Block force pushes and branch deletion.
- Require a PR before changes enter main, with appropriate automated checks.
- Initially require no second-person approval; the ordinary authorized
  commit/push/merge workflow can create and merge its PR after checks pass.
- Retain a narrowly scoped administrator bypass through PRs for exceptional
  recovery, with a visible record.

Before enabling required checks, ensure they always report a result for their
applicable PRs. Account for documentation-only changes, path filters and
`[skip ci]`; a required skipped workflow can otherwise block merging indefinitely.
Do not require all four package rebuilds for an unrelated documentation change.
Choose exact check identities and validate the resulting merge workflow first.

Protecting main also covers changes to the release workflows. Keep the
exact-branch restrictions on the signing environment and review the source
before dispatch.
See [GitHub's rules](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/available-rules-for-rulesets)
and [PR-only bypass settings](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository).

## Initial qualification

The protected direct Host job passed signing, notarization, stapling, final
package permission checks and temporary-keychain cleanup in
[run 35011167754](https://github.com/instinctual/plank/actions/runs/35011167754)
at source `ca36e48123d58cc84104f6fab5df59c35d14f05e`. This is not live
installation/recovery acceptance or qualification of the signed Client job.
The initial reusable-workflow version received empty secret values despite
environment metadata being present; the direct environment-protected job is
the qualified path. Do not restore that indirection or broaden secret access.

All four 1.0.105 release packages were subsequently rebuilt from mainline
`78e068edf9240de44e2aea5949dd94df713468b0` on hosted runners. The signed Client
job passed in [run 35018367944](https://github.com/instinctual/plank/actions/runs/35018367944),
including package launch/version, dependency closure, signing, notarization,
stapling, Gatekeeper and temporary-keychain cleanup. Both Mac release jobs
started without reviewer approval under the branch-restricted policy. This
qualifies the hosted packaging path, not live hardware behavior.

Clean bootstrap runs qualify the public-clone path and expose missing
prerequisites. Do not silently
switch to paid larger runners, older SDKs or reduced CUDA architectures when a
standard runner is insufficient; record the resource limitation first.

### Exact-input dependency caches

All four products support dependency caching (including unsigned and signed
Mac jobs). The workflow uses independent exact keys, receipts, restore and save
operations for each dependency group. A Cargo lockfile change must not rebuild
FFmpeg or Boost, and a Mac FFmpeg patch must not redownload Qt.

| Product | Independent cache groups |
| --- | --- |
| Linux Host | Rust toolchain, Cargo downloads (including vendor-test dependencies), FFmpeg/codec build tree, Boost sources |
| Ubuntu Client | Rust toolchain; Cargo downloads; FFmpeg libraries/source/archive |
| macOS Host | Rust toolchain; Cargo downloads (capture/encoding/audio use Apple frameworks) |
| macOS Client | Rust toolchain; Cargo downloads; native-library install/source/download tree; Qt |

The Linux Host FFmpeg build tree is one coupled cache.
Mac FFmpeg, OpenSSL, Opus and pkgconf remain a coupled group because
their current bootstrap shares one installation prefix. Never restore
overlapping directories from independent keys. Qt is outside that prefix.

`scripts/ci/dependencies/` contains the existing build recipes, split so each
fingerprint hashes only its own preparation commands, versions, flags and
required patches. Keep such inputs in the relevant recipe, not in the shared
`bootstrap.sh` orchestration wrapper. The Host FFmpeg group additionally hashes
build-relevant tracked files and source gitlinks. The disabled Vulkan pins,
patches and test files do not change the Rocky media key. Inside the v3
namespace the Rocky FFmpeg fingerprint uses schema 5 and Ubuntu uses schema 4.
Both Client library groups verify the shared identity patch. Mac restores
also verify the VideoToolbox hardware patch. Both checks require exact context.

Rust toolchain changes invalidate Rust and Cargo downloads; transport and
vendor-test manifests/locks invalidate only their Cargo group. Linux Host
library keys retain header, toolchain and runtime-library versions; Mac keys retain
SDK/compiler/build tools without the runner image date or unrelated OS build identity. Ubuntu keys use the qualified OS/architecture, actual
compiler/build-tool versions, development packages and relevant ABI/protocol
packages, not the runner image date or unrelated desktop/runtime packages.
Native development packages remain conservative inputs because FFmpeg
auto-detects optional libraries. Unrelated PHP SDK packages are excluded: FFmpeg
does not use them, and GitHub image updates can change PHP independently.
Downloads/source-only groups do not depend on those C/C++ build tools.
All keys remain product/platform-specific; compiled-library keys retain exact
build paths and Mac Client native/Qt keys retain the explicit deployment target.
Rust/Cargo downloads and Boost sources are relocatable. Cache policy uses an
explicit schema revision instead of hashing the orchestration helper itself. Application-only
changes do not invalidate dependency keys. OS packages are still installed by
the package manager on each disposable runner; CUDA architecture coverage and
all dependency versions/build flags are unchanged.

The composite action `.github/actions/dependency-cache` handles the same
restore/verify and seal/save sequence for all four products. Each group can hit
or miss independently. The save step calculates keys once, checks and seals
only missing or changed entries, and skips uploads for verified hits.
Job-local hit bookkeeping stays outside the archives. The narrow Rust/Cargo allowlist excludes credentials/configuration
and compiled target objects. Dependency caches never contain application,
package or signing state. Compiler reuse uses a separate store on both Linux
products and the two unsigned Mac jobs.

Each dependency restore requires an exact key, a matching receipt and all
required outputs. The build verifies FFmpeg patches independently. If a
restored dependency is incomplete, verification fails. Use a clean bootstrap
to diagnose a failure.

#### Historical v2 qualification

The `plank-<product>-<dependency>-v2-<digest>` keys could not restore the
old monolithic v1 caches. Hosted v2 cold population
passed for all four products at
`ad1a4a40e429e7712a4c01dd1aa4d74e68e5c3bb` in
[run 35654558827](https://github.com/instinctual/plank/actions/runs/35654558827).
The Ubuntu package passed but artifact finalization returned HTTP 403. Its
same-source [recovery run 35655809810](https://github.com/instinctual/plank/actions/runs/35655809810)
restored and verified all three groups in 24 seconds, bootstrapped in two
seconds and passed application/package checks and artifact upload. This proves
Ubuntu warm reuse, not partial-hit or all-platform warm qualification. Linux
Host passed packaging and all six strengthened loss matrices on its first
hosted attempt; Mac results are unsigned, not distribution installers.

### Ubuntu compiler-output reuse

The Ubuntu job additionally uses the distro `sccache` tool for C/C++ and Rust.
Job-local compiler-name wrappers point to the real `/usr/bin/` compilers through
sccache; no system compiler, user machine or shipped runtime is replaced.
Rust uses `RUSTC_WRAPPER` with incremental compilation disabled. Cache entries
are compiler results, not reused build trees, complete executables or installers.
Cargo's cc-rs also recognizes that wrapper, so `HOST_CC`/`HOST_CXX` name the
real `/usr/bin/` compilers rather than wrapping the PATH wrappers a second time.
A small hosted compile check validates both invocation forms before the suite.
Every run creates clean sources/build directories, runs the existing tests,
links and packages the selected version, and verifies the finished DEB.

Only the bounded job-local `compiler-cache` directory is archived. The wrapper,
server socket, reports, Cargo configuration/credentials and signing material are
not included. Caches restore within GitHub's existing branch/default-branch
boundaries; public pull requests cannot save them. Save occurs only after a
successful build and tests. Linux jobs skip the snapshot upload when they
restored the same revision. Compiler snapshots can use a toolchain prefix
because sccache checks each compiler, source, header and flag. Prepared
dependency caches still require an exact receipt and source/patch verification.

`clean_bootstrap=true` bypasses both kinds of cache. Compiler hit/miss statistics
are retained in the Qt qualification artifact and job summary, including failed
builds when setup succeeded. A second identical hosted run must demonstrate
actual C/C++ and Rust hits and unchanged qualification gates; a successful cache
upload alone does not qualify reuse. A first build after this policy change is
expected to populate new keys once. Do not bypass branch isolation to import
feature-branch artifacts into main.

### Unsigned macOS compiler reuse

Unsigned desktop jobs verify the pinned Apple Silicon sccache archive and
check repeated compilation and changed-header invalidation. Both products
cache eligible Rust compilations. Qt builds additionally wrap Clang for C
and C++. Each product gets a 512 MiB local store. The key includes the SDK
build, Xcode, compiler, deployment floor, Rust pin, tool recipe and paths.
Linking, test binaries and application assembly run from clean directories.
The Host compiles Objective-C sources individually and preserves source order
at link time. The two synthetic preview servers share objects except for the
TLS close implementation under test. The production Host has its own
compilation flags and object directory. A hosted probe verifies an actual
Objective-C cache hit and a miss after a header edit before clearing its
test counters.

The Host overlaps registry and display checks, then runs the isolated display
lease, retirement and HTTPS tests with temporary identities and ephemeral
ports. Cross-user port handoff and its negative control still run in
sequence. The Mac Client runs connectivity alongside desktop controls.
Ubuntu runs five offscreen layouts alongside the isolated Wayland launcher.
Each group collects the exit status and log of every child. One failed
child fails the group.

An unsigned Mac job that restored a snapshot and recorded zero compiler
misses after the probe skips the duplicate upload. Signed package jobs
and clean bootstraps skip this object store. Use
`Report Mac compiler reuse` in the job summary to inspect actual hits.

### Compiler snapshot retention

Run `python3 scripts/maintenance/prune-compiler-caches.py` for a read-only
inventory. The [maintenance workflow](../../../.github/workflows/compiler-cache-maintenance.yml)
runs every six hours on upstream `main`. Only this job has Actions write
permission for cache deletion. Manual runs default to a dry run.

For each product, toolchain and cache version it keeps two recent snapshots
on main and one on each active feature branch. The final snapshot on a
deleted branch can be removed when a matching default-branch copy exists.
It deletes by cache ID and ignores dependency keys, PR refs and unfamiliar
formats. GitHub can still evict caches under storage pressure.

#### Historical v1 four-product qualification

All listed runs passed full application build/tests after dependency bootstrap;
Linux jobs also passed package gates. Mac runs here were unsigned, not deployment
or signing qualification. Existing signed release gates remain unchanged.

| Product | Cold run | Warm run | Bootstrap cold / warm | Warm restore |
| --- | --- | --- | --- | --- |
| Linux Host | 35144970937, attempt 1 | 35144970937, attempt 2 (Host job only) | 4m29s / 23s | 12s |
| Ubuntu Client | 35146540028 | 35147537196 | 5m06s / 3s | 4s |
| macOS Host | 35144970937, attempt 1 | 35145530809 | 11s / 2s | 4s |
| macOS Client | 35144970937, attempt 1 | 35145993419 | 6m26s / 16s | 14s |

These are dependency-phase times, not total-job benchmarks. OS package
installation, source checkout/key selection, fresh application builds/tests
and packaging still take time. Linux Host dependency-source checkout was about
4m19s in both runs, outside the bootstrap times shown.

Host and initial Mac runs used `478edad0ee302c22c713df1cb67b4c4c185340a5`;
the Mac Client warm run used docs-only successor `265fba442d690a18f85e7d232dae36241947c789`.
Ubuntu used `64f368a4fdb58cc0de267bc8f59ec108a8f43be8`, which adds its original
FFmpeg archive to the cache and required-file checks. That Ubuntu-only content
correction invalidates new cache keys without changing Host cache logic or
paths; Mac Host also passed cold run 35146543166 at that source.

The first Ubuntu warm experiment (35146202369) correctly failed the pristine-
source audit: patched sources and libraries alone are insufficient. Always
retain the original checksum-verified FFmpeg archive, which packaging extracts
for its full-source comparison. Do not disable that audit to accept a cache hit.

#### Historical v1 Mac Client qualification

The original Mac Client cache bundled native libraries and Qt under one key.
The historical runs below qualified that layout, not the new split groups.
Sources needed for licenses and independent patch verification are still
retained by v2; normal build and package checks remain mandatory.

GitHub also scopes cache access by branch. A cache saved only on one feature
branch is not available to a sibling feature branch, even with an identical
input key. Build main to populate the default-branch cache for future branches;
otherwise the first build on a new branch is cold. Do not weaken key matching
or change dependency pins to work around a normal scope miss.

PLANK builds and links in a fresh directory. The dependency caches exclude
build trees for PLANK, packages, Cargo objects, signing material and credentials.
Public pull requests may read
dependency caches but cannot save them through this workflow. Trusted jobs save
immediately after successful dependency bootstrap and independent cache sealing,
before application compilation, tests or packaging. A later product/test/notary
failure must not discard already verified dependencies. A failed bootstrap or
failed dependency verification still prevents saving; this is not an always-run
failure cache. Signed jobs bootstrap and save before injecting signing secrets
or creating a keychain, then retain their always-run signing cleanup. The signing
helper does not repeat product bootstrap. Cold-bootstrap bypass applies to every
product. The standalone fullscreen probe has no dependency cache.

To prove a fresh bootstrap, dispatch with `clean_bootstrap=true`, or use:

```bash
bash scripts/ci/dispatch.sh macos-client false --clean-bootstrap
```

This bypasses both cache restore and save. Omitting the option enables caching;
the first run for a new key is naturally cold. Cache availability and retention
are optimizations, not build requirements.

Qualification: cold unsigned run 35070457888 saved the cache after passing;
signed run 35071410245 restored the identical key after a Client-only change,
verified the required patch and completed all build/package gates. Bootstrap
took 6m32s cold versus 19s warm plus 29s restore. Do not compare total durations
as equivalent workloads: the second job additionally signed and notarized.

## Diagnosing a hosted build

Manual dispatch accepts `product=all`, `linux-host`, `linux-client`,
`macos-host` or `macos-client`.
A selected-product run has an independent
concurrency group, so retrying it does not cancel other platforms. Inspect the
failed job's first error, not the final nonzero-exit summary.

Use `bash scripts/ci/dispatch.sh linux-host` (or another product) after pushing.
It requires a clean, fully pushed branch and passes its exact expected SHA.
The policy job rejects a stale dispatch revision before costly bootstrap.

Before dispatching, inspect existing runs for that exact source SHA. If its
automatic push already started or successfully completed an applicable Linux
product job, use that job's verified package instead of starting a duplicate.
Record the workflow/job and original manifest as usual. A prior revision's
package or a skipped product is not a substitute. Signed Mac installers still
require their separate explicit signing dispatches. The 1.4.15 release used
one automatic push for both Linux packages and one signed dispatch per Mac
product, with every applicable test and package gate retained.

### macOS 26.7 Host build

The standard Host package now targets **26.7** and runs on 26.7 and newer.
Normal push/PR builds, mainline dispatch and signed Host packaging all use this
minimum. The runner stays Apple Silicon macOS27/SDK27, so the same binary and
component tests continue to exercise macOS27. Keep newer APIs behind runtime
availability checks. The Client shares the production minimum of 26.7.
Chris (cnoellert) owns 26.7 installed qualification; validate the identical
signed package on both 26.7 and 27 before recording shared-package acceptance.

From a clean, pushed main checkout, use the ordinary signed Host dispatch:

```sh
bash scripts/ci/dispatch.sh macos-host true
```

`--macos-host-min-os=26.7` remains an explicit equivalent. For a regression
comparison only, a reviewed candidate branch may request
`--macos-host-min-os=27.0`. That alternative is rejected for main, tags,
other products and ordinary push/PR runs; it does not create a second release
package. Both targets still require SDK27. Workflow concurrency separates the
targets through independent manual runs. Unsigned compiler snapshots are
specific to the deployment floor. Signing always builds fresh objects.

Mainline retains the ordinary filename, such as `plank-host_1.2.05_arm64.pkg`,
with `target_os=macos-26.7` in the manifest. Standard candidates include the
branch name. Only an explicit 27.0 comparison appends `-macos27.0` to the
version, allowing a comparison pair without overwrite. Historical 27-only
packages keep their exact names, bytes and original metadata. The collector
rejects conflicting bytes or provenance, including changing an existing
package's claimed OS floor. Never retarget or relabel signed installers.

The dispatch helper checks the exact pushed source commit. Follow
[Signed Mac candidates](#signed-mac-candidates) for an installable Host
candidate. Public push and PR jobs receive no signing credentials.

Download with the normal runbook, verify the original checksum and source
manifest, and collect the installer without changing its identity. Passing
component, signing, notarization and package gates is not installed session
acceptance. See the [Host plan](../plans/macos26-host-backport.md) for remaining
26.7/27 validation and the distinction from the earlier baseline candidate.

Diagnostic-only `macos-fullscreen-probe` additionally requires `signed=true`.
It builds the standalone AppKit probe, not either product, and uses the same
protected environment/cleanup. It skips product dependency bootstrap entirely
and uploads a separate `diagnostics/` catalog with source/hash evidence. See
`probes/macos/fullscreen-window.md`; no ordinary push/PR signs this diagnostic.
Always compare a run's `headSha` with the intended commit: an immediate dispatch
after pushing can otherwise select the prior revision during ref propagation.

- Rocky container ownership: checkout is runner-owned while the container runs
  as root. `context.py` trusts only the exact workspace. Never use a wildcard
  `safe.directory` exception.
- Rocky minor-release drift: a 9.7 image's ordinary mirror configuration can
  follow the next 9.x release. Pin the 9.7 vault **before the first package
  transaction**, including Git/Python installation. The container's existing
  `curl-minimal` is sufficient; do not conflict with it by installing `curl`.
- Download HTTP 502/503: use bounded retries of the pinned input, retaining its
  SHA-256 gate. Do not change versions or accept a partial download.
- Node.js 20 deprecation: the Node runtime embedded in a GitHub Action is
  separate from the OS `node` executable. Current pinned checkout/artifact
  actions use Node.js 24; installing a newer OS Node does not update an old
  Action.
