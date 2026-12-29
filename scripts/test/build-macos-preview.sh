#!/bin/bash
# Signed, loopback-only authenticated capture qualification, not a release.
set -euo pipefail
if [[ ($# != 3 && $# != 4) || $1 != /* || $2 != /* || $3 != /* || (${4:-} != '' && ${4:-} != --synthetic-only) ]]; then
    echo "Usage: $0 /absolute/source /absolute/empty-output /absolute/libplank_transport.a [--synthetic-only]" >&2
    exit 2
fi
source_root=$1
source "$source_root/scripts/build/macos-host-target.sh"
plank_macos_host_target
source "$source_root/scripts/build/macos-host-objects.sh"
source "$source_root/scripts/test/parallel-tests.sh"
preview_build=$2
archive=$3
if [[ $(uname -s) != Darwin ||
    $(xcrun --sdk macosx --show-sdk-version | cut -d . -f 1) -lt 27 ]]; then
    echo "Requires an authorized Apple Silicon Mac with SDK27+." >&2; exit 2
fi
if [[ ${4:-} != --synthetic-only ]]; then
    : "${PLANK_MACOS_SIGNING_IDENTITY:?Set the existing Apple Development identity SHA-1}"
    [[ $PLANK_MACOS_SIGNING_IDENTITY =~ ^[[:xdigit:]]{40}$ ]]
fi
mkdir -p "$preview_build"
[[ -z $(ls -A "$preview_build") ]]
cd "$source_root"
compile=(-O2 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -fobjc-arc -Wall -Wextra -Werror -Werror=unguarded-availability -Werror=unguarded-availability-new
    -Iapps/host/macos/auth -Iapps/host/macos/control -Iapps/host/macos/media -Iapps/host/macos/input -Iapps/host/macos/session -Itests/input -Iprotocol/plank-transport/include)
link=(-framework Foundation -framework Security -framework SystemConfiguration -framework CoreFoundation
    -framework CoreGraphics -framework AppKit -framework Network -framework CoreMedia
    -framework CoreVideo -framework ScreenCaptureKit -framework VideoToolbox -framework AudioToolbox -framework CoreAudio
    -framework Carbon -framework ApplicationServices -framework IOKit -Wl,-sectcreate,__CGPreLoginApp,__cgpreloginapp,/dev/null)
sources=(apps/host/macos/auth/authentication-session.m apps/host/macos/auth/graphical-authority.m
    apps/host/macos/session/agent-registry.m apps/host/macos/session/agent-connection.m
    apps/host/macos/session/host-runtime.m
    apps/host/macos/control/http-request.m apps/host/macos/control/server-information.m
    apps/host/macos/control/fixed-capture.m apps/host/macos/control/https-auth-server.m
    apps/host/macos/media/native-video.m apps/host/macos/media/preview-session.m apps/host/macos/media/clipboard-sync.m apps/host/macos/media/screen-capture.m apps/host/macos/audio-device/output-route.m
    apps/host/macos/media/camera-session.m apps/host/macos/camera-device/camera-producer.m apps/host/macos/camera-device/camera-signing.m \
    apps/host/macos/media/reverse-media-clock.m apps/host/macos/media/microphone-session.m apps/host/macos/audio-device/microphone-producer.m
    apps/host/macos/media/native-audio.m apps/host/macos/media/opus-encoder.m apps/host/macos/media/audio-tap.m
    apps/host/macos/input/input-events.m apps/host/macos/input/native-input.m apps/host/macos/input/quartz-input.m
    probes/macos/https-auth.m)
# Both servers use identical synthetic flags. The negative control changes
# one translation unit, so replace that object at the same link position.
synthetic=("${compile[@]}" -DPLANK_MAC_PREVIEW_TEST -DPLANK_SYNTHETIC_AUTH_TEST)
plank_macos_compile_objects "$preview_build/synthetic-objects" "${synthetic[@]}" -- \
    "${sources[@]}" tests/input/macos-fake-input.m
server_objects=("${PLANK_MACOS_OBJECTS[@]}")
link_synthetic() {
    xcrun clang -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -fobjc-arc "${link[@]}" \
        "${server_objects[@]}" "$archive" -lpthread -lm -o "$preview_build/$1"
}
link_synthetic preview-synthetic
xcrun clang "${compile[@]}" "${link[@]}" probes/macos/preview-receive.m "$archive" -lpthread -lm \
    -o "$preview_build/preview-receive"
if [[ ${4:-} = --synthetic-only ]]; then
    server="$preview_build/preview-synthetic"
    receiver="$preview_build/preview-receive"
    # Each lane owns its temporary identities, server processes and ephemeral
    # loopback ports. Keep the privileged cross-UID rebind checks serial.
    display_lease() {
        python3 tests/auth/macos-display-lease.py --server "$server" --receiver "$receiver"
        python3 tests/auth/macos-display-cancellation.py --server "$server"
    }
    display_retirement() {
        python3 tests/auth/macos-display-retirement.py --server "$server" --receiver "$receiver"
    }
    https_auth() {
        python3 tests/auth/macos-https-auth.py --server "$server" \
            --config probes/macos/https-cert.cnf --preview-receiver "$receiver"
        python3 tests/auth/macos-permission-admission.py --server "$server"
    }
    plank_parallel_tests "$preview_build/checks" display_lease display_retirement https_auth
    plank_macos_compile_objects "$preview_build/negative-control" "${synthetic[@]}" -- \
        tests/auth/macos-https-graceful-close.m
    replaced=0
    for index in "${!sources[@]}"; do
        if [[ ${sources[$index]} = apps/host/macos/control/https-auth-server.m ]]; then
            server_objects[$index]=${PLANK_MACOS_OBJECTS[0]}
            replaced=$((replaced + 1))
        fi
    done
    [[ $replaced == 1 ]]
    link_synthetic preview-graceful-close
    # Keep both synthetic binaries and all unprivileged tests in the local
    # package build. Only the full unsigned Host job exercises root transitions.
    if [[ ${PLANK_LOCAL_SIGNING:-0} == 1 || ${PLANK_LOCAL_VERIFY:-0} == 1 ]]; then
        echo 'macos_cross_uid_fixtures=separate-unsigned-check'
        exit 0
    fi
    sudo -n "$(command -v python3)" -I -B tests/auth/macos-https-handoff.py \
        --server "$server" --config probes/macos/https-cert.cnf \
        --uid "$(id -u)" --gid "$(id -g)"
    sudo -n "$(command -v python3)" -I -B tests/auth/macos-https-handoff.py \
        --server "$preview_build/preview-graceful-close" --config probes/macos/https-cert.cnf \
        --uid "$(id -u)" --gid "$(id -g)" --expect-lingering-close
    exit 0
fi
preview_app="$preview_build/PLANK Host Probe.app"
mkdir -p "$preview_app/Contents/MacOS"
install -m 0644 probes/macos/Info.plist "$preview_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleVersion 54' "$preview_app/Contents/Info.plist"
xcrun clang "${compile[@]}" "${link[@]}" -DPLANK_MAC_PREVIEW_TEST "${sources[@]}" \
    apps/host/macos/auth/account-verifier.m apps/host/macos/auth/account-channel.m -framework OpenDirectory \
    "$archive" -lpthread -lm -o "$preview_app/Contents/MacOS/plank-host-probe"
codesign --force --sign "$PLANK_MACOS_SIGNING_IDENTITY" --timestamp=none \
    --identifier la.instinctual.PLANK.Host.Probe "$preview_app"
codesign --verify --strict "$preview_app"
shasum -a 256 "$archive" "$preview_app/Contents/MacOS/plank-host-probe" \
    "$preview_build/preview-synthetic" "$preview_build/preview-receive"
