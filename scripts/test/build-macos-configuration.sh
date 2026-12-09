#!/bin/bash
# Synthetic filesystem only; no installed application, launchd, TCC or session.
set -euo pipefail
source_root=${1:?source}; output=${2:?new output}
source "$source_root/scripts/build/macos-host-target.sh"
plank_macos_host_target
mkdir "$output"
flags=(-mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -fobjc-arc -Wall -Wextra -Werror -Werror=unguarded-availability -Werror=unguarded-availability-new -I"$source_root/apps/host/macos/session")
xcrun clang "${flags[@]}" "$source_root/scripts/package/macos-configure.m" \
    "$source_root/apps/host/macos/session/host-configuration.m" -framework Foundation -o "$output/plank-configure"
xcrun clang "${flags[@]}" "$source_root/tests/packaging/macos-host-configuration.m" \
    "$source_root/apps/host/macos/session/host-configuration.m" -framework Foundation -o "$output/parser"
"$output/parser"
xcrun clang "${flags[@]}" "$source_root/tests/packaging/macos-configuration-paths.m" \
    -framework Foundation -o "$output/paths"
"$output/paths"
xcrun clang -std=c11 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -Wall -Wextra -Werror -Werror=unguarded-availability -Werror=unguarded-availability-new \
    -I"$source_root/apps/host/macos/session" "$source_root/tests/network/macos-host-timeout.c" -o "$output/timeouts"
"$output/timeouts"
python3 "$source_root/tests/packaging/test-macos-host-settings.py"
PLANK_CONFIGURE_TEST_BINARY="$output/plank-configure" python3 "$source_root/tests/packaging/test-macos-configuration.py"
