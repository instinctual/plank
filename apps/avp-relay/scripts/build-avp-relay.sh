#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Small Apple-only build: no desktop Client, FFmpeg, Qt, SDL or Rust transport.
set -euo pipefail
relay_root=$(cd "$(dirname "$0")/.." && pwd)
platform=${1:-simulator}
case "$platform" in
    simulator) sdk=xrsimulator; target=arm64-apple-xros27.0-simulator; system=visionOS ;;
    device) sdk=xros; target=arm64-apple-xros27.0; system=visionOS ;;
    macos) sdk=macosx; target=arm64-apple-macos27.0; system=Darwin ;;
    *) echo "Usage: $0 simulator|device|macos" >&2; exit 2 ;;
esac
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || {
    echo "Build on the authorized Apple Silicon Mac or Apple Silicon CI runner." >&2; exit 1;
}
sdk_path=$(xcrun --sdk "$sdk" --show-sdk-path)
sdk_version=$(xcrun --sdk "$sdk" --show-sdk-version)
[[ ${sdk_version%%.*} -ge 27 ]] || { echo "SDK27 or newer is required" >&2; exit 1; }
cmake_bin=${CMAKE_COMMAND:-cmake}
jobs=${PLANK_BUILD_JOBS:-4}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || { echo "Invalid PLANK_BUILD_JOBS" >&2; exit 2; }
build_root=${PLANK_AVP_RELAY_BUILD_ROOT:-"$relay_root/build/avp-relay"}
mkdir -p "$build_root/dependencies"
# Include the complete fixed recipe as well as source and compiler/SDK inputs.
sodium_recipe='-O2 --disable-shared --enable-static --disable-asm license-v1'
fingerprint=$( { cat "$relay_root/shared/archives/libsodium.json" "$relay_root/shared/archives/apple_sodium.py"
                 xcrun --sdk "$sdk" --show-sdk-build-version
                 printf '%s\n' "$target" "$sdk_path" "$sdk_version" "$sodium_recipe";
                 xcrun --sdk "$sdk" clang --version; } | shasum -a 256 | cut -c1-20)
dependency="$build_root/dependencies/sodium-$platform-$fingerprint"
prefix="$dependency/install"
if [[ ${2:-} == --cache-key ]]; then
    echo "key=setup-sodium-v1-$platform-$fingerprint" >> "$GITHUB_OUTPUT"
    echo "prefix=$prefix" >> "$GITHUB_OUTPUT"
    exit 0
fi
if [[ -f "$prefix/.complete" ]]; then
    (cd "$prefix" && shasum -a 256 -c .complete)
else
    archive=$(python3 "$relay_root/shared/archives/plank_archives.py" "$build_root/dependencies")
    mkdir -p "$dependency/source"
    tar -xzf "$archive" -C "$dependency/source" --strip-components=1
    python3 "$relay_root/shared/archives/apple_sodium.py" "$dependency" "$jobs" "$sdk" "$target" "$sdk_path"
    mkdir -p "$prefix/share/licenses/libsodium"
    cp "$dependency/source/LICENSE" "$prefix/share/licenses/libsodium/LICENSE"
    (cd "$prefix" && shasum -a 256 lib/libsodium.a include/sodium.h include/sodium/*.h \
        share/licenses/libsodium/LICENSE > .complete)
fi
app_build="$build_root/$platform"
# Re-detect the selected Xcode; an OS/Xcode update can remove the old compiler
# path. This refreshes configuration, not the verified dependency cache.
"$cmake_bin" --fresh -S "$relay_root/setup" -B "$app_build" -G Xcode \
    -DCMAKE_SYSTEM_NAME="$system" -DCMAKE_OSX_SYSROOT="$sdk" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=27.0 \
    -DPLANK_DEVELOPMENT_TEAM= \
    -DPLANK_BUILD_BRANCH="${PLANK_BUILD_BRANCH:-local}" \
    -DPLANK_AVP_RELAY_BUILD_NUMBER="${PLANK_AVP_RELAY_BUILD_NUMBER:-1}" \
    -DPLANK_ENABLE_TRANSPORT_TESTING="${PLANK_ENABLE_TRANSPORT_TESTING:-ON}" \
    -DPLANK_SODIUM_PREFIX="$prefix"
if [[ $platform == device && ${PLANK_AVP_CONFIGURE_ONLY:-0} == 1 ]]; then exit 0; fi
configuration=${PLANK_AVP_RELAY_CONFIGURATION:-Debug}
case "$configuration" in Debug|Release) ;; *) echo 'Expected Debug or Release' >&2; exit 2 ;; esac
"$cmake_bin" --build "$app_build" --config "$configuration" --parallel "$jobs" -- -quiet CODE_SIGNING_ALLOWED=NO
if [[ $platform == macos ]]; then
    "${CTEST_COMMAND:-ctest}" --test-dir "$app_build" -C "$configuration" --output-on-failure
fi
[[ $platform == macos ]] || configuration="$configuration-$sdk"
python3 "$relay_root/scripts/check-avp-relay-bundle.py" \
    "$app_build/$configuration/PLANK AVP Relay.app" --platform "$platform" --build-number "${PLANK_AVP_RELAY_BUILD_NUMBER:-1}"
printf '\nBuilt: %s/%s/PLANK AVP Relay.app\n' "$app_build" "$configuration"
printf 'Unsigned prototype. See setup/README.md for device provisioning.\n'
