#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then echo "usage: $0 <output-dir>" >&2; exit 2; fi
: "${PLANK_RELAY_SODIUM_PREFIX:?Set the verified libsodium prefix}"
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
mkdir -p "$1"; out=$(cd -- "$1" && pwd); cd "$root"
raw="$root/../avp-relay/drawing/src"
managed="$root/../avp-relay/src"
pairing="$root/../avp-relay/shared/pairing"
sodium="$PLANK_RELAY_SODIUM_PREFIX"
version=$(<"$root/../../packaging/VERSION")
[[ $version =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]
objects=()
for src in "$raw"/{protocol,session,noise,link,client_link,client_pair,client_enrollment,identity}.c "$pairing"/{confirm,cpace}.c; do
    name=${src##*/}; obj="$out/raw-${name%.c}.o"
    xcrun clang -O0 -D_DARWIN_C_SOURCE -DPLTR_SOFTWARE_VERSION=\"$version\" -I"$raw" -I"$pairing" -I"$sodium/include" -c "$src" -o "$obj"
    objects+=("$obj")
done
ar rcs "$out/raw.a" "${objects[@]}"
objects=()
for src in "$managed"/{ble_lab,protocol,session,link,noise,identity,pairing,pair_wire,client_link}.c "$pairing"/{confirm,cpace,pair_budget}.c; do
    name=${src##*/}; obj="$out/setup-${name%.c}.o"
    xcrun clang -O0 -D_DARWIN_C_SOURCE -DPLTR_SOFTWARE_VERSION=\"$version\" \
        -include apple-native/Bridge/PlankMacSetupNamespace.h -I"$managed" -I"$pairing" -I"$sodium/include" -c "$src" -o "$obj"
    objects+=("$obj")
done
xcrun clang -O0 -Iapple-native/Bridge -I"$managed" -I"$pairing" -I"$sodium/include" -c apple-native/Bridge/PlankMacSetup.c -o "$out/setup-wrapper.o"
objects+=("$out/setup-wrapper.o")
ar rcs "$out/setup.a" "${objects[@]}"
xcrun clang -O0 -D_DARWIN_C_SOURCE -Iapple-native/Bridge -I"$managed" -I"$pairing" -I"$sodium/include" apple-native/Tests/PlankMacSetupTests.c \
    "$out/setup.a" "$sodium/lib/libsodium.a" -o "$out/setup-test"
"$out/setup-test"
cpp=(-std=c++17 -O0 -DPLANK_NATIVE_MAC_WACOM -Iapple-native/Bridge -Iapp/streaming/input -I../../protocol/plank-transport/include -I../client/app/streaming/input -I"$raw" -I"$pairing" -I"$sodium/include")
xcrun clang++ "${cpp[@]}" apple-native/Bridge/PlankMacRelay.cpp apple-native/Tests/PlankMacRelayTests.cpp \
    "$out/raw.a" "$sodium/lib/libsodium.a" -o "$out/relay-core"
"$out/relay-core"
xcrun clang++ "${cpp[@]}" -DPLANK_MAC_RELAY_TEST_NO_MAIN -c apple-native/Tests/PlankMacRelayTests.cpp -o "$out/worker.o"
xcrun clang++ "${cpp[@]}" -c apple-native/Bridge/PlankMacRelay.cpp -o "$out/relay.o"
xcrun clang -O0 -Iapple-native/Bridge -c apple-native/Bridge/PlankMacRelayPermissions.c -o "$out/permission.o"
xcrun swiftc -swift-version 6 -Onone -parse-as-library -import-objc-header apple-native/Bridge/PlankMacRelay.h \
    -Xcc -include -Xcc apple-native/Bridge/PlankMacSetup.h \
    -Xcc -include -Xcc apple-native/Tests/PlankMacRelaySocketFixture.h \
    apple-native/Sources/PlankMacRelayHost.swift apple-native/Sources/PlankMacRelayUSBInventory.swift shared/Models/PlankDrawingHandoff.swift \
    apple-native/Tests/PlankMacRelaySocketTests.swift "$out/worker.o" "$out/relay.o" "$out/permission.o" \
    "$out/setup.a" "$out/raw.a" "$sodium/lib/libsodium.a" -lc++ -framework IOKit -o "$out/relay-socket"
"$out/relay-socket"
