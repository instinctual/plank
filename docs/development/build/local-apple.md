# Local Apple builds

## Development builds

From a clean, trusted PLANK checkout on the Linux Builder, commit the edit
locally and choose one product. No push or GitHub job is needed.

```bash
scripts/build/local-apple.sh host
scripts/build/local-apple.sh client
scripts/build/local-apple.sh vision
scripts/build/local-apple.sh relay
scripts/build/local-apple.sh ipad
scripts/build/local-apple.sh pilot
```

The desktop Host and Qt Client use focused development checks. Vision and
iPad produce unsigned Xcode device archives and check the app version,
VideoToolbox linkage and debug symbols. Relay builds the unsigned visionOS
Setup app. The native Mac pilot also runs shared Apple component tests.
None of these commands launch an app, access a headset, create a distributable
installer or upload an archive. They do not replace installed session tests.

The Mac keeps its canonical checkout on its original branch. The dispatcher
sends missing commits as a SHA-256-verified Git bundle. Each product runs
from a clean detached worktree under `$PLANK_DEP_ROOT/work/local-<product>`
on the Mac. The worker reports the source commit and elapsed time. Products
have separate locks. After an interrupted build, confirm its processes have
stopped before removing the product's empty `$PLANK_DEP_ROOT/work/<product>.active` directory.

An edit to an existing Client source file can reuse the previous successful
development project's C++ objects and Cargo target. The dispatcher checks
the tools, installed libraries, build flags and source changes, reruns
recursive qmake and runs the development tests. A failed build, dependency
or project change, or an added or removed source triggers a clean rebuild.
The development project is never used for a signed installer.

## Local verification

For unsigned desktop checks run `scripts/build/local-apple.sh client --verify`
or `scripts/build/local-apple.sh host --verify` from a clean, reviewed commit.
These checks run in a separate output directory. The three privileged Host
fixtures still require the manual hosted run for a release. The Mac Client
fullscreen test needs an unlocked graphical session.

Use the [native build guide](apple-native-builds.md#ordinary-builds) for
unsigned Vision, iPad, native Mac and Relay Setup verification and numbered
archives. The verification and archive commands cannot submit to TestFlight.

## Signed Mac installers

Use a clean, reviewed checkout. Run one command from the Linux Builder.

```bash
scripts/build/local-apple.sh host --sign
scripts/build/local-apple.sh client --sign
scripts/build/local-apple.sh both --sign
```

Use the first two commands for a single installer. The last builds the
Host and Qt Client together. Both support macOS 26.7 and newer. For an
explicit Host comparison on a feature branch, append `27.0` to the Host
command. The standalone `fullscreen-probe --sign` diagnostic targets 27.0
and goes under `diagnostics/`, separate from desktop packages.

Feature branches use a lowercase hyphenated name and produce qualified
candidate versions. Release packages require the current pushed `main`.
The dispatcher records the revision, product, branch and deployment target
before starting a one-shot job in the Mac build user's graphical session.
The job uses a fresh Git worktree and private Keychain. It requires no
Terminal, SSH agent forwarding or administrator rights. The Client test
briefly shows a color ramp in a real Metal window.

A headless builder can run the Client checks with an active display and
an unlocked graphical session. During the fullscreen check, leave Screen
Sharing connected if disconnecting it locks the desktop. Having a console
owner alone does not establish that the desktop is unlocked.

If `MacQtWindowTest::nativeWindowResizeHideAndShutdown` times out during
fullscreen entry, check the screen lock and display before retrying.
The test waits up to 15 seconds for AppKit to confirm entry, the window to
have fullscreen style and the Qt scene and window sizes to match. Once
the desktop is available, retry the Client with
`scripts/build/local-apple.sh client --sign` from the same clean revision.
Keep the original failure log. The offscreen platform cannot exercise
this transition.

The dedicated Mac is a trusted signing endpoint. Anyone who controls the
builder account, its SSH key or the source it runs can affect signing.
Keep unreviewed code and all public pull requests on
[hosted workers](github-builds.md). A local opt-in prevents accidental
dispatch. The SSH account itself must already be trusted.

Only accepted, stapled and Gatekeeper-approved installers enter the Mac
catalog. The Linux Builder checks the complete result against the request,
including product, source commit, target, architecture, version, file size
and SHA-256 after stapling. Find the verified installers in
`artifacts/packages/candidates/<version>-<branch>/macos/` or
`artifacts/packages/releases/<version>/macos/`. A comparison build with
different bytes goes under `artifacts/packages/runs/<job>/`. Verify
`sha256sum -c SHA256SUMS` from the corresponding version directory.

For Host releases, record the matching full unsigned hosted Host check
for the [three privileged fixtures](release-build-runbook.md#local-mac-signing).
All other Host package checks run locally. Package validation covers
uninstalled files. Keep installed acceptance on both supported macOS
versions, publication and [TestFlight](apple-native-builds.md) separate.

### Resume a transfer

Use the job ID printed when dispatching. Supply the original product and
any explicit comparison target. The saved request under
`artifacts/qualification/local-apple/` identifies the original commit,
even if the checkout has moved. This command never submits a new build.
The current collector requires an explicit `full` check level for signed
candidates. For an older candidate that predates this field, use its
original revision's collector. Release manifests omit the candidate level.

```bash
scripts/build/local-apple.sh both --collect "$job"
```

The collector stops waiting after 90 minutes. Check the Mac's private
`$PLANK_DEP_ROOT/work/<job>/state`, product logs and Apple submission
status before retrying. Keep these files on the Mac. If a worker has
stalled, use `launchctl print "gui/$(id -u)/la.instinctual.plank.$job"`
on the Mac to confirm the job. For a confirmed stuck job, use
`launchctl bootout` with that exact service label. Check for surviving
processes before clearing a lock. Never unlock the login Keychain over SSH
or pass passwords through a build command.

## Provisioning a replacement Mac

1. Use a dedicated Apple Silicon Mac with a logged-in build account, macOS 27
   or newer, and Xcode 27 or newer with macOS, visionOS and iOS SDKs.
   Complete Xcode first launch and verify the SDKs with `xcrun`. The non-posting
   input test needs the same user signed into the desktop.
2. On the Linux Builder configure the private SSH alias `plank1-apple` in
   `~/.config/plank-builder/apple.ssh`. Use a dedicated SSH key, restrict its
   authorized entry, verify the server fingerprint out of band and pin it.
   Keep credentials, addresses and signing settings outside Git.
3. Seed a clean local Mac clone at a verified ancestor of the revisions to
   be built. Keep checkout, caches and downloads on local storage. Set the
   checkout, dependency root, work and downloads directories to mode 0700.
   Set `~/.config/plank-builder/paths.env` to mode 0600. Example exports follow.

```bash
export PLANK_CANONICAL_ROOT="$HOME/dev/plank"
export PLANK_SOURCE_ROOT="$PLANK_CANONICAL_ROOT"
export PLANK_DEP_ROOT="$HOME/Library/Caches/plank-build"
export PLANK_WORK_ROOT="$PLANK_DEP_ROOT/work"
export PLANK_RUSTUP_ROOT="$PLANK_DEP_ROOT/rustup-1.99.1"
export PLANK_CARGO_ROOT="$PLANK_DEP_ROOT/cargo"
export PLANK_MAC_CLIENT_DEPS="$PLANK_DEP_ROOT/macos-client"
export PLANK_QT_ROOT="$PLANK_DEP_ROOT/qt/6.10.2/macos"
export PLANK_BUILD_JOBS=5
export CARGO_HOME="$PLANK_CARGO_ROOT" RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export PATH="$PLANK_DEP_ROOT/tools/python/bin:$CARGO_HOME/bin:/usr/bin:/bin:/usr/sbin:/sbin"
```

4. Provide Python 3.12+, CMake 3.30+ and Ninja on this PATH. Prepare Rust
   and locked Cargo inputs with `scripts/ci/bootstrap.sh macos-host`. Add
   `aarch64-apple-visionos` and `aarch64-apple-ios` to the pinned toolchain.
   Prepare the private Qt and media libraries with
   `scripts/ci/bootstrap.sh macos-client`. Run bootstrap from outside
   the source tree with the path manifest loaded. Rebuild dependencies from
   pinned inputs when recipes or tools change.
5. Run each product once. Preserve the separate per-target download and
   dependency caches. Native builds verify the SDK, recipes and installed
   files before reusing libraries. Keep administrator rights out of the
   automated build path.

## Enable desktop signing once

In the dedicated build user's login Keychain, install the Developer ID
Application and Installer identities with their private keys. Provision
the [Host camera profile](macos-build-runbook.md) for the same Application
certificate. Use `xcrun notarytool store-credentials` interactively and
verify the saved profile from the Mac login session. Keep the private
configuration folder at mode 0700 and its files at 0600.

Create `~/.config/plank-builder/signing.env` outside Git. Export only
the following references there.

- `PLANK_MACOS_SIGNING_IDENTITY` and `PLANK_MACOS_INSTALLER_IDENTITY`
  hold the two certificate SHA-1 identifiers.
- `PLANK_MACOS_TEAM_ID` identifies the issuing team.
- `PLANK_MACOS_APP_PROVISION_PROFILE` is the absolute path to the
  Host Developer ID profile.
- `PLANK_NOTARY_PROFILE` is the saved profile name. `PLANK_NOTARY_KEYCHAIN`
  points to its Keychain file.

After verifying tool access in the build user's login session, opt in by
creating `~/.config/plank-builder/allow-local-signing` containing the word
`enabled` at mode 0600. Removing that file disables new signing requests.
The Mac must have the build user logged in with the required Keychain
accessible. If access changes, correct it on the Mac. Do not store a login
password, change the global Keychain timeout or grant broad tool access.
