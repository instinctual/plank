#!/usr/bin/env bash
# Build the real Client; dependencies are separately bootstrapped and retained.
set -euo pipefail
development=false
if [[ ${1:-} == --development ]]; then
    bash "$(dirname -- "${BASH_SOURCE[0]}")/../ci/require-development.sh"
    development=true
    shift
fi
[[ $# == 2 && $1 == /* && $2 == /* ]] || { echo 'usage: build-macos-client.sh SOURCE BUILD' >&2; exit 2; }
source_root=$1
build=$2
: "${PLANK_MAC_CLIENT_DEPS:?}"
: "${PLANK_QT_ROOT:?}"
: "${PLANK_RUSTUP_ROOT:?}"
: "${PLANK_CARGO_ROOT:?}"
: "${PLANK_BUILD_BRANCH:?Detached builds require an explicit branch}"
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 2
source "$source_root/scripts/build/macos-client-target.sh"
plank_macos_client_target
export CARGO_HOME="$PLANK_CARGO_ROOT" RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }-C strip=none" # SDK27 proc-macro guard.
source "$source_root/scripts/build/build-paths.sh"
plank_build_path_flags "$source_root" "$build"
plank_native_dependency_flags
export PATH="$PLANK_QT_ROOT/bin:$PLANK_MAC_CLIENT_DEPS/install/bin:$CARGO_HOME/bin:$PATH"
export PKG_CONFIG_PATH="$PLANK_MAC_CLIENT_DEPS/install/lib/pkgconfig"
# pkgconf itself lives in this prefix; its compiled-in "system" directories
# are private inputs, not compiler defaults, so they must not be filtered out.
export PKG_CONFIG_ALLOW_SYSTEM_CFLAGS=1 PKG_CONFIG_ALLOW_SYSTEM_LIBS=1
source "$source_root/scripts/package/package-version.sh"
plank_load_package_version "$source_root"
version=$PLANK_PACKAGE_VERSION
client="$source_root/apps/client"
python3 "$source_root/scripts/test/check-client-no-sdl.py" "$client"
test "$(qmake -query QT_VERSION)" = 6.10.2
# Unsigned CI only. Keep Qt's linker, SDK and deployment flags unchanged.
plank_client_qmake() {
    if [[ -n ${PLANK_QMAKE_COMPILER_CACHE:-} ]]; then
        [[ ${GITHUB_ACTIONS:-} == true && ${PLANK_CI_SIGNED:-false} != true ]] || exit 2
        set -- "$@" "QMAKE_CC=$PLANK_QMAKE_COMPILER_CACHE/clang" "QMAKE_CXX=$PLANK_QMAKE_COMPILER_CACHE/clang++"
    fi
    qmake "$@"
}
source "$source_root/scripts/build/rust-toolchain.sh"
plank_require_rust "$source_root"
python3 "$source_root/tests/packaging/test-macos-client-target.py"
python3 "$source_root/tests/packaging/test-macos-app-icons.py"
bash "$source_root/tests/packaging/macos-client-uninstall.sh"
bash "$source_root/tests/packaging/macos-client-install.sh"
python3 "$source_root/tests/packaging/test-macos-fullscreen.py" "$source_root"
mkdir -p "$build/tests"
run_shared_client_test() {
    local suite=$1
    mkdir -p "$build/tests/$suite"
    (
        cd "$build/tests/$suite"
        plank_client_qmake "$client/tests/$suite/$suite.pro" CONFIG+=release CONFIG-=app_bundle \
            QMAKE_MACOSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" QMAKE_APPLE_DEVICE_ARCHS=arm64 \
            "QMAKE_CXXFLAGS+=-include arm_acle.h"
        make -j"${PLANK_BUILD_JOBS:-8}"
        DYLD_LIBRARY_PATH="$PLANK_MAC_CLIENT_DEPS/install/lib" \
            PLANK_CONNECTIVITY_CAPTURE_DIR="${PLANK_ARTIFACT_ROOT:-$build}/qualification/connectivity" \
            PLANK_QT_SESSION_CAPTURE_DIR="${PLANK_ARTIFACT_ROOT:-$build}/qualification/mac-qt-session" \
            PLANK_REPO_ROOT="$source_root" PLANK_CLIENT_SOURCE="$client" \
            QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software "./$suite"
    )
}
# These small policy/network fixtures need no application objects; fail early.
source "$source_root/scripts/test/parallel-tests.sh"
desktop_controls() {
    run_shared_client_test launchersizing
    run_shared_client_test plankclientpolicy
    run_shared_client_test relaywakeclient
    run_shared_client_test macqtsession
    run_shared_client_test macnativeaudio
}
connectivity() {
    run_shared_client_test planknetwork
    run_shared_client_test internetconnectivity
}
if [[ $development == true ]]; then
    desktop_controls
else
    plank_parallel_tests "$build/tests/parallel" desktop_controls connectivity
    bash "$source_root/scripts/test/test-macos-qt-metal.sh" "$source_root" "$build/tests/qt-metal"
fi
xcrun clang++ -std=c++17 -include arm_acle.h -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -Wall -Wextra -Werror \
    -F"$PLANK_QT_ROOT/lib" -I"$client/app" "$source_root/tests/packaging/macos-client-paths.cpp" \
    -framework QtCore -Wl,-rpath,"$PLANK_QT_ROOT/lib" -o "$build/tests/client-paths-test"
"$build/tests/client-paths-test"
bash "$source_root/scripts/test/build-macos-client-permissions.sh" "$source_root" "$build/tests/permissions"
xcrun clang++ -std=c++17 -mmacosx-version-min=27.0 -Wall -Wextra -Werror \
    -I"$source_root/apps/client/app/streaming" \
    "$source_root/tests/display/macos-client-display-mode.cpp" \
    -framework CoreFoundation -o "$build/tests/client-display-mode-test"
"$build/tests/client-display-mode-test"
python3 "$source_root/tests/packaging/test-macos-quit-lifecycle.py" "$source_root"
bash "$source_root/scripts/test/test-macos-metal-scaling.sh" "$source_root" "$build/tests/metal-scaling"
python3 "$source_root/tests/packaging/test-macos-keyboard-capture.py"
python3 "$source_root/tests/packaging/test-startup-permissions.py"
# Test authorization decisions without opening audio devices or requesting TCC.
xcrun clang++ -std=c++17 -fobjc-arc -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -Wall -Wextra -Werror "$source_root/tests/audio/macos-microphone-permission.mm" \
    -framework Foundation -framework AppKit -framework AVFoundation \
    -o "$build/tests/microphone-permission-test"
"$build/tests/microphone-permission-test"
xcrun clang++ -std=c++17 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -Wall -Wextra -Werror -I"$client/app/streaming" \
    "$source_root/tests/auth/client-reconnect-policy.cpp" -o "$build/tests/client-reconnect-policy"
"$build/tests/client-reconnect-policy"
# Exercise the shared send/drain controller with actual pinned software decoders.
xcrun clang++ -std=c++17 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -Wall -Wextra -Werror -DPLANK_TEST_REAL_FFMPEG \
    -I"$client/app/streaming" "$source_root/tests/session/decode-pump.cpp" \
    $(pkg-config --cflags --libs libavcodec libavutil) -o "$build/tests/decode-pump"
DYLD_LIBRARY_PATH="$PLANK_MAC_CLIENT_DEPS/install/lib" "$build/tests/decode-pump"
xcrun clang++ -std=c++17 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -Wall -Wextra -Werror -I"$client/app/streaming" \
    -I"$client/streaming-core/src" -I"$source_root/protocol/plank-transport/include" \
    "$source_root/tests/session/decode-packet.cpp" \
    $(pkg-config --cflags --libs libavcodec libavutil) -o "$build/tests/decode-packet"
DYLD_LIBRARY_PATH="$PLANK_MAC_CLIENT_DEPS/install/lib" "$build/tests/decode-packet"
patch_file="$client/app/deploy/linux/ffmpeg-patches/0001-hevc-enable-hwaccel-for-identity-gbr.patch"
printf '%s  %s\n' eb6ef0c1076f54559b85a6bc4cc89f1c46a980da7b0f1f857258e638475085bb "$patch_file" | shasum -a 256 -c -
read -r ffmpeg_version ffmpeg_sha256 ffmpeg_revision < "$source_root/scripts/build/desktop-ffmpeg.lock"
patch --batch --fuzz=0 --reverse --dry-run -d "$PLANK_MAC_CLIENT_DEPS/src/ffmpeg-${ffmpeg_version}" -p1 < "$patch_file"
python3 "$source_root/scripts/test/check-client-ffmpeg-identity.py" \
    "$PLANK_MAC_CLIENT_DEPS/src/ffmpeg-${ffmpeg_version}/libavcodec/hevc/hevcdec.c"
python3 "$source_root/tests/packaging/test-client-ffmpeg-identity.py"
hardware_patch="$client/app/deploy/linux/ffmpeg-patches/0002-videotoolbox-require-hevc-hardware.patch"
printf '%s  %s\n' e6c0680ef435d6f9a474473e2630e708d7e2aec520b4e35254fb817f1fa8d775 "$hardware_patch" | shasum -a 256 -c -
patch --batch --fuzz=0 --reverse --dry-run -d "$PLANK_MAC_CLIENT_DEPS/src/ffmpeg-${ffmpeg_version}" -p1 < "$hardware_patch"
printf '%s  %s\n' f88b544a21f20447e41f236da464035dbb20953b05a528b399c81b798c906d4c \
    "$PLANK_MAC_CLIENT_DEPS/src/ffmpeg-${ffmpeg_version}/libavcodec/videotoolbox.c" | shasum -a 256 -c -
xcrun clang++ -std=c++17 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -Wall -Wextra -Werror -I"$client/app/streaming" \
    "$source_root/tests/video/client-hardware-formats.cpp" \
    $(pkg-config --cflags --libs libavcodec libavutil) -o "$build/tests/client-hardware-formats"
DYLD_LIBRARY_PATH="$PLANK_MAC_CLIENT_DEPS/install/lib" "$build/tests/client-hardware-formats"
xcrun clang++ -std=c++17 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -Wall -Wextra -Werror -I"$client/app/streaming" \
    -I"$client/streaming-core/src" \
    -I"$source_root/protocol/plank-transport/include" \
    "$source_root/tests/video/decoder-policy.cpp" -o "$build/tests/decoder-policy"
"$build/tests/decoder-policy"
pkg-config --modversion openssl opus libavcodec libavutil
mkdir -p "$build"
python3 "$source_root/scripts/test/check-macos-client-target.py" \
    "$PLANK_MAC_CLIENT_DEPS/install/lib" --target "$PLANK_MAC_CLIENT_MIN_MACOS" \
    > "$build/dependency-targets.json"
cd "$build"
# qmake preserves an existing bundle plist. Regenerate it from the current
# source and deployment target before restoring the visible package version.
rm -f "$build/app/plank-client.app/Contents/Info.plist"
# Recursive generation is mandatory when retaining a build: otherwise existing
# subproject Makefiles may silently retain the previous source/version/flags.
plank_client_qmake -r "$client/moonlight-qt.pro" CONFIG+=release \
    CONFIG+=plank-transport \
    CONFIG+=disable-x11 CONFIG+=disable-libva CONFIG+=disable-libdrm \
    PLANK_MAC_CLIENT_MIN_MACOS="$PLANK_MAC_CLIENT_MIN_MACOS" \
    QMAKE_MACOSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" QMAKE_APPLE_DEVICE_ARCHS=arm64 \
    PLANK_VERSION="$version" \
    "QMAKE_CFLAGS+=$PLANK_C_FILE_FLAGS" "QMAKE_CXXFLAGS+=$PLANK_C_FILE_FLAGS"
make -j"${PLANK_BUILD_JOBS:-8}" release
# Run shared topology and toolbar geometry on every Mac Client candidate.
suites=(bookmarks pollingthread outputtopology hostchoices plankdisplaymode desktopstage
        macquitshortcut macapplication mackeyboardcapture plankpresentation macrawwacom
        macclipboardsync changelog authenticationtakeover hosttruststore hosttlsguard macdisplayretry)
if [[ $development == true ]]; then
    suites=(bookmarks outputtopology desktopstage macquitshortcut macapplication
            mackeyboardcapture plankpresentation hosttlsguard)
fi
for suite in "${suites[@]}"; do
    run_shared_client_test "$suite"
done
# Dummy input only: no microphone permission or physical recording on builders.
for timed in 0 1; do
mkdir -p "$build/tests/client-microphone-$timed"
(
    cd "$build/tests/client-microphone-$timed"
    plank_client_qmake "$source_root/tests/audio/client-microphone.pro" "PLANK_CLIENT_SOURCE=$client" \
        "PLANK_TIMED_CAPTURE_TEST=$timed" \
        "QMAKE_CXXFLAGS+=-include arm_acle.h" \
        CONFIG+=release QMAKE_MACOSX_DEPLOYMENT_TARGET="$MACOSX_DEPLOYMENT_TARGET" QMAKE_APPLE_DEVICE_ARCHS=arm64
    make -j2
    DYLD_LIBRARY_PATH="$PLANK_MAC_CLIENT_DEPS/install/lib" ./client-microphone
)
done
# Exercise the actual input worker with a queued drag, without a host or UI.
cc -std=gnu11 -Wall -Wextra -Werror -Wno-unused-parameter -DNDEBUG \
    -arch arm64 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -I"$client/streaming-core/src" \
    -I"$source_root/protocol/plank-transport/include" \
    "$source_root/tests/session/native-input-wire.c" \
    "$build/streaming-core/libstreaming-core.a" \
    -o "$build/tests/native-input-wire"
"$build/tests/native-input-wire"
cc -std=gnu11 -Wall -Wextra -Werror -Wno-unused-parameter -DNDEBUG \
    -arch arm64 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -I"$client/streaming-core/src" \
    -I"$source_root/protocol/plank-transport/include" \
    "$client/streaming-core/tests/native-input-bounds.c" \
    "$build/streaming-core/libstreaming-core.a" \
    -o "$build/tests/native-input-bounds"
"$build/tests/native-input-bounds"
for fixture in native-input-wire queue-ownership control-recovery; do
    xcrun clang -std=gnu11 -Wall -Wextra -Werror -Wno-unused-parameter -DNDEBUG \
        -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
        -I"$client/streaming-core/src" \
        -I"$source_root/protocol/plank-transport/include" \
        "$client/streaming-core/tests/$fixture.c" \
        "$build/streaming-core/libstreaming-core.a" \
        -lpthread -lm -o "$build/tests/common-$fixture"
    "$build/tests/common-$fixture"
done
bash "$source_root/scripts/test/test-audio-timestamps.sh" "$client" \
    "$build/tests/audio-timestamps" "$build/streaming-core/libstreaming-core.a"
plist="$build/app/plank-client.app/Contents/Info.plist"
# Install the approved Client icon in the base bundle, before any development
# or distribution signing. All packaging paths inherit this exact artwork.
resources="$build/app/plank-client.app/Contents/Resources"
mkdir -p "$resources" "$build/plank.iconset"
xcrun clang -fobjc-arc -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -Wall -Wextra -Werror \
    "$source_root/scripts/package/macos-app-icon.m" -framework Foundation \
    -framework CoreGraphics -framework ImageIO -o "$build/macos-app-icon"
"$build/macos-app-icon" "$source_root/branding/assets/plank-client-macos.png" "$build/plank.iconset"
iconutil -c icns "$build/plank.iconset" -o "$resources/plank.icns"
test -s "$resources/plank.icns"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIconFile plank' "$plist"
# Remove only qmake's inherited icon from this newly rebuilt app bundle.
if [[ -f "$resources/moonlight.icns" ]]; then
    rm "$resources/moonlight.icns"
fi
test "$(/usr/libexec/PlistBuddy -c 'Print :NSPrefersDisplaySafeAreaCompatibilityMode' "$plist")" = false
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $PLANK_BASE_VERSION" "$plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $PLANK_BASE_VERSION" "$plist"
if /usr/libexec/PlistBuddy -c 'Print :PLANKVersion' "$plist" >/dev/null 2>&1; then
    /usr/libexec/PlistBuddy -c "Set :PLANKVersion $version" "$plist"
else
    /usr/libexec/PlistBuddy -c "Add :PLANKVersion string $version" "$plist"
fi
python3 "$source_root/scripts/test/check-macos-client-target.py" \
    "$build/app/plank-client.app" --target "$PLANK_MAC_CLIENT_MIN_MACOS" \
    > "$build/client-targets.json"
