# Build the native Apple clients

PLANK Vision and the native Mac and iPad pilots build from one PLANK checkout.
Their transport, wire headers, drawing library and relay registration types come
from the same commit. The shipping Qt desktop Client has a separate build.
The standard workflow builds for a Mac, a Vision Pro and an iPad.
Both simulators are optional. See the [native Apple build and delivery guide](../../../../docs/development/build/apple-native-builds.md)
for manual simulator builds and TestFlight.

## Targets

| Target | Product | Minimum OS | Rust target |
| --- | --- | --- | --- |
| `device` | PLANK Vision | visionOS 26.0 | `aarch64-apple-visionos` |
| `simulator` | PLANK Vision simulator | visionOS 26.0 | `aarch64-apple-visionos-sim` |
| `ios-device` | iPad pilot | iPadOS 26.0 | `aarch64-apple-ios` |
| `ios-simulator` | iPad pilot simulator | iPadOS 26.0 | `aarch64-apple-ios-sim` |
| `macos` | Native Mac pilot | macOS 26.7 | `aarch64-apple-darwin` |

Use Apple Silicon, Xcode with SDK 27 or newer for the selected target, Python
3.12 or newer, CMake 3.30 or newer, Ninja, Git, curl, make and rustup.
The recipe checks each app for VideoToolbox linkage and rejects FFmpeg
libraries or decoder symbols. Installed streaming and hardware acceptance are tracked
in the [project handoff](../../../../HANDOFF.md).

## Build from a clean checkout

The example below builds for a Vision device. For an existing clean checkout,
start at its root and skip the clone and `cd` commands. For another platform,
substitute the matching platform and Rust target from the table.

```bash
git clone --no-recurse-submodules https://github.com/instinctual/plank.git
cd plank
source scripts/build/rust-toolchain.sh
rustup toolchain install "$(plank_rust_channel "$PWD")" --profile minimal --target aarch64-apple-visionos

recipe=apps/apple-client/scripts/apple-native/build.py
work_parent="$HOME/Library/Caches/plank-native"
mkdir -p "$work_parent"
work="$(mktemp -d "$work_parent/vision.XXXXXX")/work"
python3 "$recipe" prepare --platform device --work "$work" --cache "$work_parent/downloads"
python3 "$recipe" verify  --platform device --work "$work"
python3 "$recipe" deps    --platform device --work "$work"
python3 "$recipe" build   --platform device --work "$work" --configuration Release
```

Use a fresh work directory per build. The download directory can be reused.
The [input manifest](inputs.json) pins Opus and the target SDKs. All three
clients and both Relay builds use the [shared libsodium pin](../../../avp-relay/shared/archives/libsodium.json).
Rust follows the [root toolchain](../../../../rust-toolchain.toml).
Cargo resolves the shared transport from its [lockfile](../../../../protocol/plank-transport/Cargo.lock).

`prepare` verifies and extracts the release archives. `verify`
checks the prepared source, checksums and checkout commit. `deps` builds the
media libraries and fetches locked Cargo inputs. `build` checks those inputs
and builds the app with Cargo offline. The work directory contains
`prepared.json`, `dependencies.json` and `application.json` with source,
toolchain and output provenance.

## Tests and provenance

Run the recipe tests with `python3 apps/apple-client/scripts/apple-native/test_build.py`.
On a build Mac, `bash apps/apple-client/scripts/apple-native/test.sh "$work/policy-tests"`
also runs the native input, registration, audio and video fixtures. Use a fresh
output directory for each test run.

The [original recipe and qualification records](https://github.com/instinctual/plank/blob/925a514b673a5d862d9184ded21c2f12773374a4/apps/apple-client/scripts/apple-native/README.md)
identify the earlier Vision and Mac pilot builds. The [AVP source history](../../../avp-relay/ORIGINS.md)
records the managed and drawing relay origins.
