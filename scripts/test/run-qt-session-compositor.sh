#!/usr/bin/env bash
set -euo pipefail

# Run only on the Ubuntu builder. This starts a separate headless compositor,
# private session bus and in-memory settings; it never joins the user's desktop.
: "${PLANK_QT_SESSION_TEST_BUILD:?Set the existing Qt-session test build directory}"
command -v gnome-shell >/dev/null
command -v dbus-run-session >/dev/null
if [[ -z ${PLANK_QT_CLIENT_BINARY:-} || ${PLANK_QT_CHECK_SCREEN_SELECTION:-0} == 1 ]]; then
    test -x "$PLANK_QT_SESSION_TEST_BUILD/tests/qtsession"
fi
runtime=$(mktemp -d /tmp/plank-qt-compositor.XXXXXXXX)
chmod 0700 "$runtime"
if [[ -n ${PLANK_QT_COMPOSITOR_REPORT:-} ]]; then
    # The disposable runner needs this diagnostic after a failed startup too.
    # It contains only this isolated compositor, never a user's desktop/log.
    trap 'if [[ -f "$runtime/compositor.log" ]]; then cp "$runtime/compositor.log" "$PLANK_QT_COMPOSITOR_REPORT"; fi' EXIT
fi
export XDG_RUNTIME_DIR="$runtime"
export XDG_CONFIG_HOME="$runtime/config" XDG_STATE_HOME="$runtime/state" XDG_CACHE_HOME="$runtime/cache"
export GSETTINGS_BACKEND=memory
unset DISPLAY WAYLAND_DISPLAY

dbus-run-session -- bash -eu -c '
    second_output=()
    if test "${PLANK_QT_CHECK_SCREEN_SELECTION:-0}" = 1; then
        second_output+=(--virtual-monitor 2560x1440)
    fi
    gnome-shell --headless --wayland --no-x11 --wayland-display plank-qt-test \
        --virtual-monitor 1920x1080 "${second_output[@]}" >"$XDG_RUNTIME_DIR/compositor.log" 2>&1 &
    compositor_pid=$!
    trap '\''kill "$compositor_pid" 2>/dev/null || true; wait "$compositor_pid" 2>/dev/null || true'\'' EXIT
    for attempt in $(seq 1 100); do
        if test -S "$XDG_RUNTIME_DIR/plank-qt-test"; then break; fi
        kill -0 "$compositor_pid" 2>/dev/null || { echo "Headless compositor failed; inspect its local log" >&2; exit 1; }
        sleep 0.1
    done
    test -S "$XDG_RUNTIME_DIR/plank-qt-test"
    export WAYLAND_DISPLAY=plank-qt-test
    export QT_QPA_PLATFORM=wayland
    export QSG_RHI_BACKEND=opengl
    unset QT_QUICK_BACKEND
    if test "${PLANK_QT_CHECK_SCREEN_SELECTION:-0}" = 1; then
        "$PLANK_QT_SESSION_TEST_BUILD/tests/qtsession" selectedScreenSurvivesHiddenCreation independentFullscreenSessions
        exit
    fi
    if test -n "${PLANK_QT_CLIENT_BINARY:-}"; then
        python3 "$PLANK_SOURCE_ROOT/scripts/test/smoke-qt-client.py" \
            --binary "$PLANK_QT_CLIENT_BINARY" --reports "$PLANK_QT_LAUNCHER_REPORTS"
        if test -n "${PLANK_QT_NAVIGATION_DRIVER:-}"; then
            profile="$XDG_RUNTIME_DIR/saved-bookmark-test"
            report="$PLANK_QT_LAUNCHER_REPORTS/navigation-wayland"
            mkdir -p "$profile" "$report"
            if ! env XDG_CONFIG_HOME="$profile/config" XDG_DATA_HOME="$profile/data" \
                XDG_CACHE_HOME="$profile/cache" XDG_STATE_HOME="$profile/state" \
                HAS_DESKTOP_ENVIRONMENT=1 PLANK_UI_TWO_BOOKMARKS=1 PLANK_UI_REPORT="$report" \
                timeout 45 env LD_PRELOAD="$PLANK_QT_NAVIGATION_DRIVER" "$PLANK_QT_CLIENT_BINARY" \
                >"$report/launcher.log" 2>&1; then
                cat "$report/launcher.log" >&2
                find "$profile" -name "*.log" -exec tail -40 {} \;
                exit 1
            fi
            test -s "$report/workstations-two-bookmarks.png"
        fi
        exit
    fi
    "$PLANK_QT_SESSION_TEST_BUILD/tests/qtsession"
    "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --native-child --fullscreen --quit-after 2
    if test "${PLANK_QT_CHECK_PRECISION:-0}" = 1; then
        # Only the decorated shell/native scene is the proposed architecture.
        # The direct decorated QQuickView remains a separate negative comparison.
        precision_status=0
        "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --precision-check --native-child || precision_status=1
        "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --precision-check --native-child --fullscreen || precision_status=1
        "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --precision-check --native-child --roundtrip || precision_status=1
        "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --precision-check --native-child --fullscreen --roundtrip || precision_status=1
        "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --video-precision-check --native-child || precision_status=1
        "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --video-precision-check --native-child --fullscreen || precision_status=1
        "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --video-precision-check --native-child --roundtrip || precision_status=1
        "$PLANK_QT_SESSION_TEST_BUILD/probe/plank-qt-session-probe" --video-precision-check --native-child --fullscreen --roundtrip || precision_status=1
        exit "$precision_status"
    fi
'
# Logs are intentionally retained in the named, owner-only temporary directory.
printf 'Compositor log retained in %s\n' "$runtime"
