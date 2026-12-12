#!/usr/bin/env bash
# Run pure native policies on the build Mac; does not connect to a Host/Relay.
set -euo pipefail
if [[ $# != 1 ]]; then echo "usage: $0 <fresh-test-output-directory>" >&2; exit 2; fi
repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
output=$1
[[ ! -e "$output" ]] || { echo "Use a fresh test output directory" >&2; exit 2; }
mkdir -p "$output"
python3 "$repo/scripts/apple-native/test_build.py"
vision="$repo/visionos-native"
shared="$repo/shared"
registration="$repo/../avp-relay/shared/registration"
xcrun --sdk macosx clang -std=c11 -D_DARWIN_C_SOURCE -Wall -Wextra -Werror \
    -c "$shared/Bridge/PlankAddress.c" -o "$output/address.o"
xcrun --sdk macosx clang -I"$shared/Bridge" "$output/address.o" \
    "$vision/Tests/PlankAddressTests.c" -o "$output/addresses"
"$output/addresses"
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    -import-objc-header "$shared/Bridge/PlankAddress.h" "$output/address.o" \
    "$shared/Networking/PlankNetwork.swift" "$shared/Tests/PlankNetworkTests.swift" \
    -o "$output/vision-network"
"$output/vision-network"
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$vision/Sources/PlankWindowSize.swift" "$vision/Tests/PlankWindowSizeTests.swift" \
    -o "$output/window-size"
"$output/window-size"
xcrun --sdk macosx swiftc -Onone -parse-as-library \
    "$registration/DrawingRegistrationRequest.swift" "$registration/DrawingRegistrationReceipt.swift" \
    "$vision/Tests/DrawingRegistrationTests.swift" -o "$output/drawing-registration"
PLANK_HANDOFF_FIXTURES="$repo/../avp-relay/tests/fixtures/plank-drawing-handoff-v1" "$output/drawing-registration"
xcrun --sdk macosx clang++ -std=c++17 -Wall -Wextra -Werror \
    -I"$repo/../../protocol/plank-transport/include" -I"$repo/../client/app/streaming/video" \
    -c "$shared/Bridge/PlankVideoSamples.cpp" -o "$output/video-samples.o"
# Exercise the shared bookmark limits in this Mac-hosted session suite.
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library -DPLANK_NATIVE_VIDEO -DPLANK_VISION_SESSION_TESTS \
    -import-objc-header "$shared/Bridge/PlankVideoSamples.h" "$output/video-samples.o" -lc++ \
    "$shared/Models/PlankStreamRequest.swift" "$shared/Services/PlankHardwareVideoDecoder.swift" \
    "$shared/Services/HostStore.swift" \
    "$shared/Models/HostBookmark.swift" "$shared/Services/PlankHostTrust.swift" \
    "$shared/Services/PlankHTTPError.swift" "$shared/Session/PlankMacHost.swift" \
    "$shared/Session/PlankSessionRecovery.swift" "$shared/Tests/PlankSessionTests.swift" \
    -o "$output/vision-session"
"$output/vision-session"
xcrun --sdk macosx clang++ -std=c++17 -Wall -Wextra -Werror \
    "$shared/Bridge/PlankVisionMeter.cpp" "$vision/Tests/test_vision_meter.cpp" -o "$output/vision-meter"
"$output/vision-meter"
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$shared/Services/PlankTimingCapture.swift" \
    "$shared/Video/PlankVideoMetrics.swift" "$vision/Sources/PlankSessionToolbar.swift" "$vision/Tests/PlankSessionToolbarTests.swift" \
    -o "$output/vision-toolbar"
"$output/vision-toolbar"
MACOSX_DEPLOYMENT_TARGET=26.7 xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$shared/Models/HostBookmark.swift" "$shared/Services/HostStore.swift" \
    "$shared/Services/PlankBookmarkStatus.swift" "$shared/Services/PlankRelayWake.swift" \
    "$shared/Tests/PlankBookmarkStatusTests.swift" "$shared/Tests/PlankRelayWakeTests.swift" \
    -o "$output/native-bookmarks"
python3 "$shared/Tests/run-wake-checks.py" "$output/native-bookmarks"
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$shared/Models/HostBookmark.swift" "$shared/Models/PlankTopologyDecoder.swift" \
    "$shared/Models/PlankAudioFormat.swift" "$shared/Services/PlankHTTPError.swift" \
    "$shared/Services/PlankHostTrust.swift" "$shared/Services/PlankHTTPClient.swift" "$shared/Session/PlankMacHost.swift" \
    "$shared/Services/PlankBookmarkStatus.swift" "$shared/Session/PlankSessionRecovery.swift" \
    "$shared/Tests/PlankServerInfoTests.swift" \
    -o "$output/server-info"
python3 "$shared/Tests/run-server-info-checks.py" "$output/server-info"
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$shared/Models/HostBookmark.swift" "$shared/Services/PlankHostTrust.swift" \
    "$shared/Tests/PlankHostTrustTests.swift" -o "$output/host-trust"
"$output/host-trust"
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$shared/Models/HostBookmark.swift" "$shared/Services/PlankLiveBitrate.swift" \
    "$vision/Tests/PlankLiveBitrateTests.swift" -o "$output/live-bitrate"
"$output/live-bitrate"
# Exercise approval, stored identities and reconnects against the shared
# fixtures without opening a real Keychain or starting a drawing session.
xcrun --sdk macosx swiftc -Onone -parse-as-library -DPLANK_TABLET_RELAY \
    "$registration/DrawingHandoffContract.swift" \
    "$shared/Models/PlankDrawingHandoff.swift" "$shared/Models/PlankRelayRegistry.swift" \
    "$shared/Services/PlankDrawingIdentityStore.swift" \
    "$vision/Tests/Plank"{DrawingHandoff,DrawingMigration,DrawingTrustState,RelayPicker,RelayTransport}Tests.swift \
    "$shared/Tests/PlankDrawingTests.swift" -o "$output/drawing"
"$output/drawing"
for name in Presentation MouseCapture ControlReceiver SessionStartupDeadline WacomPreflight TabletInputPolicy SessionFocus VideoDecoderRecovery RelayApprovalRoutes; do
    command=(xcrun --sdk macosx swiftc -Onone -parse-as-library
        "$shared/Services/Plank${name}.swift")
    if [[ $name == SessionStartupDeadline ]]; then
        command+=(-swift-version 6 "$shared/Services/PlankHTTPError.swift")
    fi
    if [[ $name == VideoDecoderRecovery ]]; then
        command+=("$shared/Services/PlankHardwareVideoDecoder.swift")
    fi
    command+=("$vision/Tests/Plank${name}Tests.swift" -o "$output/$name")
    "${command[@]}"
    "$output/$name"
done
for name in AudioFormat AudioLevel; do
    xcrun --sdk macosx swiftc -Onone -parse-as-library \
        "$shared/Models/Plank${name}.swift" \
        "$vision/Tests/Plank${name}Tests.swift" -o "$output/$name"
    "$output/$name"
done
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$shared/Models/HostBookmark.swift" \
    "$shared/Models/PlankBookmarkDraft.swift" \
    "$shared/Tests/PlankBookmarkSessionPolicyTests.swift" -o "$output/bookmark-session"
"$output/bookmark-session"
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$shared/Models/HostBookmark.swift" \
    "$shared/Models/PlankDesktopCanvas.swift" \
    "$shared/Models/PlankTopologyDecoder.swift" \
    "$shared/Models/PlankStreamRequest.swift" \
    "$shared/Services/HostStore.swift" \
    "$vision/Tests/PlankDesktopCanvasTests.swift" -o "$output/desktop-canvas"
"$output/desktop-canvas" "$repo/apple-native/Tests/Fixtures/output-topology-v13.json"
xcrun --sdk macosx clang "$shared/Bridge/PlankRawHidFrame.c" \
    "$vision/Tests/test_raw_hid_frame.c" -o "$output/raw-hid-frame"
"$output/raw-hid-frame"
printf 'Native pure policy and raw frame checks passed.\n'
xcrun --sdk macosx swiftc -swift-version 6 -Onone -parse-as-library \
    "$shared/Services/PlankInputQueue.swift" "$shared/Input/PlankControlKeyOwnership.swift" \
    "$vision/Tests/PlankInputPressureTests.swift" -o "$output/input-pressure"
"$output/input-pressure"
for suite in PlankRawHidSessionBridgeTests PlankControlBridgeTests PlankPenBridgeTests; do
    xcrun --sdk macosx clang -std=c11 -D_DARWIN_C_SOURCE -DPLANK_NATIVE_TRANSPORT=1 \
        -I "$repo/../../protocol/plank-transport/include" "$vision/Tests/$suite.c" \
        "$shared/Bridge/PlankRawHidFrame.c" -Wl,-dead_strip,-undefined,dynamic_lookup \
        -o "$output/$suite"
    "$output/$suite"
done
