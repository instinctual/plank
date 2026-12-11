# Native Apple build inputs

This recipe builds native Client dependencies from public sources and compiles
an **unsigned** application. It does not install, launch, enroll, or distribute
the application. Keep signing and device acceptance in the release workflow.
The desktop Qt Client has its own build entry point.

## Scope and checkpoints

Run the recipe from `apps/apple-client` in a clean PLANK checkout. The tested checkpoints before this recipe are:

| Target | Runtime | Publication | Minimum OS | Retained test OS |
| --- | --- | --- | --- | --- |
| Vision build 46 | `d0056978e823a7f9a999efe9336cdb155aa61f35` | `5f2d28a10a0a1a113b7618bcf4e7b1e521f00725` | visionOS 26.0 | visionOS 27.0.1, from October 4 device evidence |
| Mac pilot build 24 | `5db90ffeb7568105a664df0f340c5769c79b0603` | `04675c95c9486e8f22d7587348d705bb44aeb1a4` | macOS 15.0 | macOS 26.7 |

The integrated Mac pilot targets macOS 26.7 and still needs installed qualification on 26.7 and 27.
Deployment-target and SDK settings do not establish that acceptance. These
recipes reproduce source inputs and explicit build settings, not historical
signed binary hashes. The fresh Vision FFmpeg build uses minimum OS 26.0;
the retained library used 2.0, beneath the app's 26.0 minimum.

## Inputs

[`inputs.json`](inputs.json) is the authoritative input lock for this recipe.
It pins public repository commits, release archive SHA-256 values and the
expected contents of patched FFmpeg files. Cargo's committed lockfile resolves
the transport's Rust dependencies. The protocol and vendored Quinn code stay
in the parent repository; they are not copied into Client.

Both accepted native builds used Rust **1.96.0**, as recorded in their compiler
fingerprints. The selected parent source declares **1.89.0**. The recipe
verifies that parent declaration remains intact and explicitly selects 1.96.0
for native builds with `RUSTUP_TOOLCHAIN`; it never changes the global default.
Do not resolve this distinction by silently using a moving `stable` toolchain.

| Dependency | Version | Treatment |
| --- | --- | --- |
| FFmpeg | 9.0.1 | Shared on Mac, static on Vision; verified platform patch |
| libopus | 1.6.1 | Static, float API, optional neural extensions disabled |
| libsodium | 1.0.22 | Static; Mac assembly disabled as in the retained build |
| Parent transport | `6c6865562713d265a657dec613f55169ccb379b2` | Original native parent plus reconciled Kymux gitlink only |
| Kymux | `8654cfece0fe5f3ab35177f520ca9378f6d35c24` | Stale-video retirement plus shipping packet draining and admission regressions |
| Drawing Relay | `029721f9b60833d36aa31f4da558cf8325e111ca` | Shared raw protocol/crypto sources |
| Managed Relay | `73a3743e10c8031b7f5f34105d22f207e8783397` | Mac Setup codec only |
| PLANK wire header | `protocol/plank-transport/include/plank.h` | Tracked by the same PLANK commit as the native Client |

The historical accepted builds used parent `e532a5e1691cfa62c325169b8fc29a601f544382`
and Kymux `4647272e43330fad3fbe31cdb60ca6127d34764a`. The current recipe changes
only that parent's Kymux gitlink. Kymux retains shipping completed-packet draining
`3f7a9d8618978287186e5d6ce0eaa067743cb06c` and resolves incoming video groups
after capacity eviction, including an updated retirement-boundary check.
Object, group and byte limits are unchanged. These changed transport inputs
require their own component/build evidence; they do not replace historical
accepted device evidence or move native transport to current parent main.

The imported native checkpoint used the same wire header bytes as the PLANK tree.
Build receipts record the PLANK commit, native Client source tree and wire-header blob.
The managed Setup codec is fetched from the official PLANK AVP Relay repository.

Vision uses the exported VideoToolbox patch in
[`patches/0001-videotoolbox-support-visionos.patch`](patches/0001-videotoolbox-support-visionos.patch).
It omits the OpenGL ES compatibility key that the visionOS SDK makes unavailable.
Mac reuses the tracked identity-GBR HEVC patch under
`app/deploy/linux/ffmpeg-patches/`; its original attribution is preserved.
Before compilation, every source file is compared with the verified archive
plus the selected patch. Missing/extra files, other edits, executable-bit changes,
symlink substitutions and `.orig`/`.rej` residue stop the build.

## Requirements

Use an Apple Silicon Mac with full Xcode 27 or newer selected, Python 3.12 or
newer, CMake 3.30 or newer, Ninja, Git, curl, patch, make and rustup. This native build
does not require Qt, SDL, OpenSSL, a private builder, or signing credentials.

Install the explicit Rust toolchain and desired targets once:

```sh
rustup toolchain install 1.96.0 --profile minimal
rustup target add --toolchain 1.96.0 aarch64-apple-visionos
# For a simulator compile:
rustup target add --toolchain 1.96.0 aarch64-apple-visionos-sim
```

Use a clean PLANK checkout. All application sources and shared wire headers
are present in the initial checkout.

```sh
git clone --no-recurse-submodules https://github.com/instinctual/plank.git
cd plank/apps/apple-client
```

## Build

Choose `device`, `simulator`, or `macos`; the separate iPad pilot uses
`ios-device` or `ios-simulator` (iPadOS 26, arm64). Install Rust targets
`aarch64-apple-ios` and `aarch64-apple-ios-sim` for that pilot. Its static FFmpeg
build uses the maintained identity-GBR patch, not the Vision-only SDK patch.
The new target is development work, not accepted device support. See
[`ios-native/README.md`](../../ios-native/README.md) for its scope.
Use a fresh work directory per platform
and attempt. Only release archives are reused through a checksum-verified cache;
old prepared source and installed dependency trees are not substituted.

```sh
export PLANK_NATIVE_WORK="$HOME/Library/Caches/plank-native/device"
export PLANK_NATIVE_ARCHIVES="$HOME/Library/Caches/plank-native/downloads"
python3 scripts/apple-native/build.py prepare --platform device \
  --work "$PLANK_NATIVE_WORK" --cache "$PLANK_NATIVE_ARCHIVES"
python3 scripts/apple-native/build.py deps --platform device --work "$PLANK_NATIVE_WORK"
python3 scripts/apple-native/build.py build --platform device --work "$PLANK_NATIVE_WORK" \
  --client "$PLANK_CLIENT_SOURCE"
```

`prepare` obtains the exact public Git commits and verifies/unpacks/patches the
archives. `deps` independently verifies the sources, fetches locked Cargo inputs,
and builds FFmpeg, Opus and sodium into the work directory. `build` verifies
the dependency inventory and selected Client source, then compiles with signing
disabled and Cargo offline in an isolated Cargo cache. Apple Silicon's linker may
emit an ad-hoc executable signature; developer/distribution signing and signed
resource envelopes are rejected. Generated libraries, receipts and the app live under
the work directory. A failed stage does not remove or overwrite an existing app.
Use a new work directory after failure; diagnosis remains available in the old one.

The Mac recipe requires a Client commit with the Mac pilot; the Vision checkpoint
alone does not contain that target. Mac FFmpeg uses shared libraries in the
private work prefix. This compile bundle is not a relocatable release package;
embedding dependencies, release signing and distribution are separate gates.

## Verification

```sh
python3 scripts/apple-native/test_build.py
bash scripts/apple-native/test.sh "$HOME/Library/Caches/plank-native/policy-tests"
python3 scripts/apple-native/build.py verify --platform device --work "$PLANK_NATIVE_WORK"
```

`prepared.json`, `dependencies.json`, and `application.json` record the input lock,
platform, exact compiler/SDK versions and output inventory/hash. They are local
build evidence; do not publish machine paths or private logs in PRs. Compilation
does not requalify Wacom initialization, trust, precision fallback, audio clocks,
session interruption or network performance. The local policy runner checks
Wacom preflight, held-input release/recovery, focus, decoder recovery, alternate
approval routes, audio formats/levels and raw frame validation with assertions
enabled. It does not establish device acceptance. Carry the accepted device tests
forward and qualify changed behavior separately before production release.
