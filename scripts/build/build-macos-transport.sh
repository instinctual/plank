#!/bin/bash
# Build and qualify the shared transport on the authorized macOS builder.
set -euo pipefail
if [[ $# != 2 || $1 != /* || $2 != /* ]]; then
    echo "Usage: $0 /absolute/source-worktree /absolute/build-directory" >&2
    exit 2
fi
source_root=$1
source "$source_root/scripts/build/macos-host-target.sh"
plank_macos_host_target
transport_build=$2
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ||
      $(xcrun --sdk macosx --show-sdk-version | cut -d . -f 1) -lt 27 ]]; then
    echo "Requires an authorized Apple Silicon builder and SDK27+." >&2
    exit 2
fi
: "${PLANK_CARGO_ROOT:?Set the Mac builder Cargo cache path}"
: "${PLANK_RUSTUP_ROOT:?Set the Mac builder Rustup path}"
export CARGO_HOME="$PLANK_CARGO_ROOT" RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export PATH="$CARGO_HOME/bin:$PATH"
# Rust's debug stripping can misalign proc-macro LINKEDIT on macOS 27.
# Retain this workaround until removal is qualified on both supported Host targets.
# See https://github.com/rust-lang/rust/issues/157750.
export RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }-C strip=none"
source "$source_root/scripts/build/build-paths.sh"
plank_build_path_flags "$source_root" "$transport_build"
plank_native_dependency_flags
export SDKROOT
SDKROOT=$(xcrun --sdk macosx --show-sdk-path)
export CARGO_TARGET_DIR="$transport_build"
cd "$source_root"
source "$source_root/scripts/build/rust-toolchain.sh"
plank_require_rust "$source_root"
test -f protocol/plank-transport/Cargo.lock
test -f third_party/kyber-kymux/kyproto/Cargo.toml
test -f third_party/quinn-proto-0.11.19/PLANK-PATCH.md
python3 scripts/build/verify-quinn-udp.py
git rev-parse HEAD
expected_kymux=$(git rev-parse HEAD:third_party/kyber-kymux)
test "$(git cat-file -t "$expected_kymux")" = tree
git diff --quiet HEAD -- third_party/kyber-kymux
printf 'Kymux source tree: %s\n' "$expected_kymux"
features=()
if [[ ${PLANK_MACOS_SENDER_TIMING:-0} == 1 ]]; then
    features=(--features sender-timing)
elif [[ ${PLANK_MACOS_SENDER_TIMING:-0} != 0 ]]; then
    echo 'PLANK_MACOS_SENDER_TIMING must be 0 or 1' >&2; exit 2
fi
# macOS ships Bash3.2, where an empty array is unbound under nounset.
cargo build --locked --release ${features[@]+"${features[@]}"} --manifest-path protocol/plank-transport/Cargo.toml
cargo test --locked --release ${features[@]+"${features[@]}"} --manifest-path protocol/plank-transport/Cargo.toml
# Keep deterministic parser/state, source/repair and reliable-lane checks on
# the hosted builder. The unchanged strict loss/performance matrix is separately
# qualified on the authorized development Mac; hosted scheduling also fails it
# with the previously accepted sender. See the release build runbook.
PLANK_TRANSPORT_CARGO_FEATURES=${features[1]:-} \
    bash scripts/test/run-plank-transport-native-loopback.sh --functional-only
shasum -a 256 "$transport_build/release/libplank_transport.a"

# Exercise the same real C ABI as Linux, with Apple platform link libraries.
# Bind loopback only; no product service or external authentication bypass.
probe_tmp=$(mktemp -d "$transport_build/ffi-loopback.XXXXXX")
trap 'rm -f "$probe_tmp/key.pem" "$probe_tmp/cert.pem" "$probe_tmp/cert.der" "$probe_tmp/native-ffi-loopback"; rmdir "$probe_tmp"' EXIT
xcrun clang -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" -std=c11 -Wall -Wextra -Wpedantic -Werror \
    -Iprotocol/plank-transport/include \
    "${PLANK_MACOS_LOOPBACK_SOURCE:-$source_root/probes/network/plank-transport/native-ffi-loopback.c}" \
    "$transport_build/release/libplank_transport.a" \
    -framework Security -framework SystemConfiguration -framework CoreFoundation \
    -lpthread -lm -o "$probe_tmp/native-ffi-loopback"
certificate_config=${PLANK_MACOS_LOOPBACK_CERT_CONFIG:-"$source_root/probes/macos/loopback-cert.cnf"}
test -f "$certificate_config"
# Explicit v3 avoids LibreSSL's v1 default; Rustls correctly rejects v1.
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -config "$certificate_config" \
    -keyout "$probe_tmp/key.pem" -out "$probe_tmp/cert.pem" >/dev/null 2>&1
openssl x509 -in "$probe_tmp/cert.pem" -outform DER -out "$probe_tmp/cert.der"
certificate_hash=$(shasum -a 256 "$probe_tmp/cert.der")
certificate_hash=${certificate_hash%% *}
"$probe_tmp/native-ffi-loopback" 127.0.0.1:47489 127.0.0.1:47489 localhost \
    "$probe_tmp/cert.pem" "$probe_tmp/key.pem" "$certificate_hash"
"$probe_tmp/native-ffi-loopback" 127.0.0.1:47490 127.0.0.1:47490 localhost \
    "$probe_tmp/cert.pem" "$probe_tmp/key.pem" "$certificate_hash" "$probe_tmp/cert.der"
