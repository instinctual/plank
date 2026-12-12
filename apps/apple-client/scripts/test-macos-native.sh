#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then echo "usage: $0 <output-dir>" >&2; exit 2; fi
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$1"
out=$(cd -- "$1" && pwd)
cd "$root"
xcrun swiftc -swift-version 6 -Onone -parse-as-library -DPLANK_NATIVE_MAC_WACOM \
    apple-native/Sources/PlankMacInputPolicy.swift shared/Services/PlankInputQueue.swift \
    shared/Input/PlankControlKeyOwnership.swift \
    shared/Services/PlankWacomPreflight.swift apple-native/Tests/PlankMacPolicyTests.swift -o "$out/mac-policy"
"$out/mac-policy"
xcrun swiftc -swift-version 6 -Onone -parse-as-library \
    shared/Video/PlankCursor.swift apple-native/Sources/PlankMacCursorOverlay.swift apple-native/Sources/PlankMacWindowPresentation.swift apple-native/Sources/PlankMacInputPolicy.swift \
    apple-native/Sources/PlankMacDisplayGeometry.swift \
    shared/Models/HostBookmark.swift apple-native/Tests/PlankMacPresentationTests.swift -o "$out/mac-presentation"
"$out/mac-presentation"
xcrun swiftc -swift-version 6 -Onone -parse-as-library \
    apple-native/Sources/PlankMacWindowPresentation.swift apple-native/Sources/PlankMacInput.swift apple-native/Sources/PlankMacLocalControls.swift \
    shared/Video/PlankCursor.swift apple-native/Sources/PlankMacCursorOverlay.swift apple-native/Sources/PlankMacInputPolicy.swift \
    apple-native/Sources/PlankMacDisplayGeometry.swift apple-native/Sources/PlankMacSessionWindows.swift \
    shared/Models/HostBookmark.swift apple-native/Tests/PlankMacLocalControlsTests.swift -o "$out/mac-local-controls"
"$out/mac-local-controls"
xcrun clang++ -std=c++17 -O0 -DPLANK_NATIVE_MAC_WACOM -Iapple-native/Bridge \
    -I../../protocol/plank-transport/include -I../client/app/streaming/input apple-native/Bridge/PlankMacWacom.cpp \
    apple-native/Tests/PlankMacWacomLifetimeTests.cpp -o "$out/mac-wacom-lifetime"
"$out/mac-wacom-lifetime"
xcrun clang++ -std=c++17 -O0 -DPLANK_NATIVE_MAC_WACOM -Iapple-native/Bridge \
    -I../../protocol/plank-transport/include -I../client/app/streaming/input -c apple-native/Bridge/PlankMacWacom.cpp -o "$out/mac-wacom-wrapper.o"
xcrun clang++ -std=c++17 -O0 -DPLANK_NATIVE_MAC_WACOM -Iapple-native/Bridge \
    -I../../protocol/plank-transport/include -I../client/app/streaming/input -c apple-native/Tests/PlankMacWacomWorkerDriver.cpp -o "$out/mac-wacom-worker.o"
xcrun swiftc -swift-version 6 -Onone -parse-as-library -DPLANK_NATIVE_MAC_WACOM \
    -import-objc-header apple-native/Tests/PlankMacWacomWorkerDriver.h -Iapple-native/Bridge \
    apple-native/Sources/PlankMacTabletSource.swift apple-native/Sources/PlankMacWacomSession.swift apple-native/Sources/PlankMacInputPolicy.swift \
    shared/Services/PlankInputQueue.swift shared/Services/PlankWacomPreflight.swift \
    shared/Input/PlankControlKeyOwnership.swift \
    shared/Services/PlankTabletInputPolicy.swift \
    apple-native/Tests/PlankMacWacomWorkerTests.swift "$out/mac-wacom-wrapper.o" "$out/mac-wacom-worker.o" \
    -lc++ -o "$out/mac-wacom-worker"
"$out/mac-wacom-worker"
xcrun swiftc -swift-version 6 -Onone -parse-as-library \
    shared/Services/PlankWacomPreflight.swift visionos-native/Tests/PlankWacomPreflightTests.swift -o "$out/relay-preflight"
"$out/relay-preflight" > "$out/relay-preflight.log" 2>&1
xcrun swiftc -swift-version 6 -Onone -parse-as-library \
    shared/Services/PlankHardwareVideoDecoder.swift shared/Services/PlankVideoDecoderRecovery.swift \
    visionos-native/Tests/PlankVideoDecoderRecoveryTests.swift -o "$out/decoder-recovery"
"$out/decoder-recovery"
xcrun swiftc -swift-version 6 -Onone -parse-as-library \
    shared/Services/PlankTabletInputPolicy.swift visionos-native/Tests/PlankTabletInputPolicyTests.swift -o "$out/tablet-policy"
"$out/tablet-policy"

xcrun swiftc -swift-version 6 -Onone -parse-as-library \
    apple-native/Sources/PlankMacDisplayGeometry.swift apple-native/Sources/PlankMacInputPolicy.swift \
    shared/Video/PlankCursor.swift apple-native/Sources/PlankMacCursorOverlay.swift apple-native/Sources/PlankMacWindowPresentation.swift \
    shared/Models/HostBookmark.swift shared/Models/PlankTopologyDecoder.swift \
    shared/Services/PlankVideoSurfaces.swift apple-native/Tests/PlankMacMultipleScreensTests.swift -o "$out/mac-multiple-screens"
"$out/mac-multiple-screens" apple-native/Tests/Fixtures/output-topology-v13.json

# The Pencil receiver and raw Wacom presentation flags coexist in Mac builds.
xcrun swiftc -swift-version 6 -Onone -parse-as-library \
    -DPLANK_NATIVE_MAC_WACOM -DPLANK_PENCIL_RELAY_RECEIVER \
    apple-native/Sources/PlankMacTabletSource.swift \
    shared/Input/PlankPencilModifiers.swift shared/Input/PlankPencilRelayWire.swift \
    shared/Services/PlankInputQueue.swift \
    shared/Input/PlankControlKeyOwnership.swift \
    apple-native/Tests/PlankMacPencilTests.swift -o "$out/mac-pencil"
"$out/mac-pencil"

xcrun swiftc -swift-version 6 -Onone -parse-as-library -DPLANK_PENCIL_RELAY_RECEIVER \
    apple-native/Sources/PlankMacLocalControls.swift \
    apple-native/Tests/PlankMacPencilSettingsTests.swift -o "$out/mac-pencil-settings"
"$out/mac-pencil-settings"
