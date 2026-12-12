#!/usr/bin/env bash
# Synthetic-only recovery gates. Suitable for a hosted macOS runner.
set -euo pipefail
source_root=${1:?absolute source required}
source "$source_root/scripts/build/macos-host-target.sh"
plank_macos_host_target
source "$source_root/scripts/build/macos-host-objects.sh"
output=${2:?new absolute output required}
[[ $source_root = /* && $output = /* && $(uname -s) = Darwin ]]
mkdir "$output"
common=(-mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -fobjc-arc -Wall -Wextra -Werror -Werror=unguarded-availability -Werror=unguarded-availability-new
    -I"$source_root/apps/host/macos/control" -I"$source_root/apps/host/macos/auth")
frameworks=(-framework Foundation -framework AppKit -framework ColorSync -framework CoreGraphics -framework Security
    -framework SystemConfiguration -framework Network -framework IOKit)
bash "$source_root/scripts/test/build-macos-auth.sh" "$source_root" "$output/auth"
# Only the test object redirects virtual-class lookup; production compilation
# always uses the real framework classes. CG/IOKit stubs are test-link-only.
plank_macos_compile_objects "$output/stub" -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -fobjc-arc -Wall -Wextra -Werror -Werror=unguarded-availability -Werror=unguarded-availability-new \
    -DNSClassFromString=PLANKTestClassFromString -I"$source_root/apps/host/macos/control" -- \
    "$source_root/apps/host/macos/control/desktop-display.m"
stub=${PLANK_MACOS_OBJECTS[0]}
plank_macos_compile_objects "$output/layout" "${common[@]}" -- \
    "$source_root/apps/host/macos/control/display-layout.m"
xcrun clang "${common[@]}" "${frameworks[@]}" "$stub" "${PLANK_MACOS_OBJECTS[@]}" \
    "$source_root/tests/auth/macos-display-recovery.m" -o "$output/display-recovery-test"
"$output/display-recovery-test"
xcrun clang "${common[@]}" "${frameworks[@]}" "$stub" "${PLANK_MACOS_OBJECTS[@]}" \
    "$source_root/tests/auth/macos-display-readiness.m" -o "$output/display-readiness-test"
"$output/display-readiness-test"
plank_macos_compile_objects "$output/topology" "${common[@]}" -DPLANK_SYNTHETIC_AUTH_TEST -- \
    "$source_root/apps/host/macos/control/http-request.m" \
    "$source_root/apps/host/macos/control/server-information.m" \
    "$source_root/apps/host/macos/control/fixed-capture.m" \
    "$source_root/apps/host/macos/control/https-auth-server.m" \
    "$source_root/apps/host/macos/auth/authentication-session.m" \
    "$source_root/apps/host/macos/auth/graphical-authority.m" \
    "$source_root/probes/macos/https-auth.m"
xcrun clang -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -fobjc-arc "${frameworks[@]}" \
    "${PLANK_MACOS_OBJECTS[@]}" -o "$output/https-auth-synthetic"
python3 "$source_root/tests/auth/macos-topology-recovery.py" \
    "$output/https-auth-synthetic" "$source_root/probes/macos/https-cert.cnf"
