# Apple development builds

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
stopped before removing the product's empty `active` directory.

The Apple development environment is for reviewed source only. Never use
this command for an untrusted PR. Continue using [hosted builds](github-builds.md)
for public CI and signed Mac candidates, and the
[native Apple workflow](apple-native-builds.md) for TestFlight.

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
   files before reusing libraries. Full Host installer and cross-user
   handoff tests remain on protected workers. Do not add unattended sudo
   to the development account.
