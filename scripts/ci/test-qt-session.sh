#!/usr/bin/env bash
# No product installation, credentials, remote desktop, or physical GPU required.
set -euo pipefail
: "${PLANK_SOURCE_ROOT:?}" "${PLANK_DEP_ROOT:?}" "${PLANK_WORK_ROOT:?}"
[[ ${GITHUB_ACTIONS:-} == true || ( ${PLANK_LOCAL_CONTAINER:-} == linux-client && -f /run/.containerenv ) ]]
quick=${PLANK_LOCAL_QUICK_CLIENT:-0}
if [[ $quick != 0 ]]; then
    [[ $quick == 1 && ${PLANK_LOCAL_MODE:-} == candidate && ${PLANK_LOCAL_CONTAINER:-} == linux-client &&
       -f /run/.containerenv && -z ${GITHUB_ACTIONS:-} && ${PLANK_BUILD_BRANCH:-} =~ ^[a-z0-9][a-z0-9-]*$ &&
       $PLANK_BUILD_BRANCH != main && $PLANK_BUILD_BRANCH != release && $PLANK_BUILD_BRANCH != release-* ]] || exit 2
fi
source /etc/os-release
test "$ID:$VERSION_ID" = ubuntu:26.04
test "$(qmake6 -query QT_VERSION)" = 6.10.2
# Keep software-only qualification explicit even if a future runner exposes
# a render device. Physical Intel acceptance belongs to a separate live test.
mapfile -t vulkan_test_drivers < <(dpkg -L mesa-vulkan-drivers | grep -E '/lvp_icd(\.x86_64)?\.json$')
test "${#vulkan_test_drivers[@]}" -eq 1
export VK_DRIVER_FILES="${vulkan_test_drivers[0]}" LIBGL_ALWAYS_SOFTWARE=1
export PLANK_CLIENT_FFMPEG_WORK="$PLANK_DEP_ROOT/client-ffmpeg"
export PKG_CONFIG_PATH="$PLANK_CLIENT_FFMPEG_WORK/install/lib/pkgconfig"
export LD_LIBRARY_PATH="$PLANK_CLIENT_FFMPEG_WORK/install/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PLANK_QT_SESSION_TEST_BUILD="$PLANK_WORK_ROOT/qt-session-tests"
reports="$PLANK_WORK_ROOT/qt-session-reports"
mkdir -p "$reports"
phase_start=$SECONDS
plank_qt_phase_complete() {
    local now=$SECONDS
    printf '| %s | %ss |\n' "$1" "$((now - phase_start))" >> "$GITHUB_STEP_SUMMARY"
    phase_start=$now
}
printf '### Ubuntu Client checks\n\n| Phase | Elapsed |\n| --- | ---: |\n' >> "$GITHUB_STEP_SUMMARY"
cd "$PLANK_SOURCE_ROOT"
source scripts/test/parallel-tests.sh
{
    git rev-parse HEAD
    qmake6 -query QT_VERSION
    echo 'software_gpu_only=true hardware_acceptance=not-performed live_session=not-qualified'
} > "$reports/source.txt"
# The package builder runs the ordinary Wacom fixture, including on standalone
# builds. Exercise the separately instrumented worker here.
input_and_upgrade_checks() {
    PLANK_WACOM_SANITIZERS=1 ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
        UBSAN_OPTIONS=halt_on_error=1 \
        bash scripts/test/test-linux-wacom.sh "$PLANK_SOURCE_ROOT/apps/client" \
        "$PLANK_WORK_ROOT/wacom-tests-asan" 2>&1 | tee "$reports/wacom-asan.log"
    python3 tests/packaging/test-client-qt-package.py 2>&1 | tee "$reports/package-upgrade.log"
}
extended_session_checks() {
    mkdir -p "$reports/offscreen"
    PLANK_QT_UI_REPORT_DIR="$reports/offscreen" \
        bash scripts/test/run-qt-session-tests.sh --with-package 2>&1 | tee "$reports/components.log"
    # Retain the standalone, non-product diagnostic for authorized hardware checks.
    # It contains no credentials and does not connect to a Host.
    cp "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" "$reports/"
    plank_qt_phase_complete 'Wacom sanitizers, upgrade and offscreen checks'
    # Each scale has its own bus, Wayland socket, settings and captures.
    mkdir -p "$reports/wayland-125"
    QT_SCALE_FACTOR=1.25 PLANK_QT_CHECK_PRECISION=1 PLANK_QT_UI_REPORT_DIR="$reports/wayland-125" \
        PLANK_QT_COMPOSITOR_REPORT="$reports/gnome-125.log" \
        bash scripts/test/run-qt-session-compositor.sh > "$reports/compositor-125.log" 2>&1 &
    scale_pid=$!
    status=0
    PLANK_QT_COMPOSITOR_REPORT="$reports/gnome.log" PLANK_QT_CHECK_PRECISION=1 PLANK_QT_UI_REPORT_DIR="$reports" \
        bash scripts/test/run-qt-session-compositor.sh 2>&1 | tee "$reports/compositor.log" || status=$?
    wait "$scale_pid" || status=$?
    cat "$reports/compositor-125.log"
    [[ $status == 0 ]] || exit "$status"
    PLANK_QT_CHECK_SCREEN_SELECTION=1 PLANK_QT_COMPOSITOR_REPORT="$reports/gnome-two-screens.log" \
        bash scripts/test/run-qt-session-compositor.sh 2>&1 | tee "$reports/screen-selection.log"
    plank_qt_phase_complete 'Wayland, scale and screen selection'
    PLANK_QT_SESSION_TEST_BUILD="$PLANK_WORK_ROOT/qt-session-tests-asan" \
        PLANK_QT_SESSION_SANITIZERS=1 ASAN_OPTIONS=detect_leaks=1:halt_on_error=1 \
        UBSAN_OPTIONS=halt_on_error=1 \
        bash scripts/test/run-qt-session-tests.sh 2>&1 | tee "$reports/sanitizers.log"
    plank_qt_phase_complete 'Instrumented components'
}
export CARGO_HOME="$PLANK_CARGO_ROOT" RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export PATH="$CARGO_HOME/bin:$PATH" CARGO_NET_OFFLINE=true
build_application() {
    bash scripts/build/build-client-package-binaries.sh "$PLANK_SOURCE_ROOT/apps/client" \
        "$PLANK_CLIENT_FFMPEG_WORK" "$PLANK_WORK_ROOT/client-build" \
        2>&1 | tee "$reports/client-build.log"
}
if [[ $quick == 1 ]]; then
    # Independent fixture roots. Wait for both before collecting an installer.
    plank_parallel_tests "$reports/quick-jobs" input_and_upgrade_checks build_application
else
    input_and_upgrade_checks
    extended_session_checks
    build_application
fi
cp "$PLANK_WORK_ROOT/client-build/tests/wacom.log" "$reports/"
(
    cd "$PLANK_WORK_ROOT/client-build"
    # Qt playback must not quietly fall back to the legacy SDL renderer.
    test -f app/release/pipewire.o || {
        echo 'Missing native playback object: app/release/pipewire.o' >&2
        exit 1
    }
    test ! -f app/release/sdlaud.o || {
        echo 'Unexpected legacy playback object: app/release/sdlaud.o' >&2
        exit 1
    }
    QT_QPA_PLATFORM=offscreen timeout 20 app/plank-client --version
) 2>&1 | tee "$reports/client-runtime.log"
plank_qt_phase_complete 'Client build, packaged fixtures and runtime checks'
# Drive both bookmark dialogs and Preferences through the actual launcher using a
# throwaway profile. The test library is never installed or linked into PLANK.
navigation="$PLANK_WORK_ROOT/client-navigation-smoke.so"
c++ -std=c++17 -shared -fPIC tests/protocol/client-navigation-smoke.cpp -o "$navigation" \
    $(pkg-config --cflags --libs Qt6Quick Qt6Qml Qt6Test)
# Exercise both a desktop where the full Displays form fits and one where it must scroll.
desktop="$PLANK_WORK_ROOT/launcher-screen.json"
echo '{"screens":[{"name":"Desktop","width":1920,"height":1440}]}' > "$desktop"
ultrawide="$PLANK_WORK_ROOT/launcher-ultrawide.json"
echo '{"screens":[{"name":"Ultrawide","width":5120,"height":2160}]}' > "$ultrawide"
plank_launcher_layout() (
    layout=$1
    scale=$layout
    platform="offscreen:configfile=$desktop"
    extra_env=()
    expected_capture=preferences-4.png
    if [[ $layout == compact ]]; then
        scale=1.25; platform=offscreen; extra_env+=(PLANK_UI_COMPACT_SCREEN=1)
    elif [[ $layout == ultrawide ]]; then
        scale=1; platform="offscreen:configfile=$ultrawide"
        extra_env+=(PLANK_UI_TWO_BOOKMARKS=1)
        expected_capture=workstations-two-bookmarks.png
    elif [[ $layout == headless ]]; then
        scale=1
        extra_env+=(PLANK_UI_HEADLESS_TOPOLOGY="$PLANK_SOURCE_ROOT/tests/protocol/output-topology-v13-virtual-primary.json")
        expected_capture=bookmark-headless.png
    fi
    profile=$(mktemp -d)
    trap 'rm -rf -- "$profile"' EXIT
    destination="$reports/navigation-$layout"
    mkdir -p "$destination" "$profile/runtime"
    chmod 700 "$profile/runtime"
    if ! env XDG_CONFIG_HOME="$profile/config" XDG_DATA_HOME="$profile/data" \
        XDG_CACHE_HOME="$profile/cache" XDG_STATE_HOME="$profile/state" XDG_RUNTIME_DIR="$profile/runtime" \
        QT_QPA_PLATFORM="$platform" QT_QUICK_BACKEND=software QT_SCALE_FACTOR="$scale" HAS_DESKTOP_ENVIRONMENT=1 "${extra_env[@]}" \
        PLANK_UI_REPORT="$destination" timeout 60 env LD_PRELOAD="$navigation" \
        "$PLANK_WORK_ROOT/client-build/app/plank-client" >"$destination/launcher.log" 2>&1; then
        cat "$destination/launcher.log"
        if [[ -d "$profile/state" ]]; then
            find "$profile/state" -type f -name '*.log' -exec tail -n 50 {} \;
        fi
        exit 1
    elif [[ ! -s $destination/$expected_capture ]]; then
        echo "Missing launcher screenshot: $expected_capture" >&2
        exit 1
    fi
)
# Each offscreen profile and the headless compositor have their own XDG
# runtime and capture directory. Keep at most two offscreen processes live.
offscreen_layouts() {
    navigation_failed=0
    layouts=(headless 1 1.25 compact ultrawide)
    for ((i=0; i<${#layouts[@]}; i+=2)); do
        pids=()
        for layout in "${layouts[@]:i:2}"; do
            plank_launcher_layout "$layout" &
            pids+=("$!")
        done
        for pid in "${pids[@]}"; do
            wait "$pid" || navigation_failed=1
        done
    done
    test "$navigation_failed" = 0
}
wayland_launcher() {
    PLANK_QT_CLIENT_BINARY="$PLANK_WORK_ROOT/client-build/app/plank-client" \
        PLANK_QT_NAVIGATION_DRIVER="$navigation" \
        PLANK_QT_LAUNCHER_REPORTS="$reports" \
        PLANK_QT_COMPOSITOR_REPORT="$reports/gnome-launcher.log" \
        bash scripts/test/run-qt-session-compositor.sh 2>&1 | tee "$reports/launcher-smoke.log"
}
if [[ $quick == 1 ]]; then
    # Test the real launcher on both backends. The extended component,
    # scaling and sanitizer suites run in normal candidates and verification.
    quick_layout() { plank_launcher_layout headless; }
    plank_parallel_tests "$reports/launcher-jobs" quick_layout wayland_launcher
    echo 'quick_client_checks=pass extended_session_checks=deferred' | tee -a "$GITHUB_STEP_SUMMARY"
else
    plank_parallel_tests "$reports/launcher-jobs" offscreen_layouts wayland_launcher
    echo 'Qt/PipeWire, Wacom, package-upgrade and launcher gates passed for the ordinary Ubuntu Client; hardware acceptance remains separate.' >> "$GITHUB_STEP_SUMMARY"
fi
test -z "$(git status --porcelain)"
plank_qt_phase_complete 'Launcher layouts and shutdown'
echo >> "$GITHUB_STEP_SUMMARY"
