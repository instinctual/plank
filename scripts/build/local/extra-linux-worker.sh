#!/usr/bin/env bash
# Runs in the disposable rootless test namespace only.
set -euo pipefail
[[ -f /run/.containerenv && $PWD == /plank/source && -z ${GITHUB_ACTIONS:-} ]] || exit 2
export PYTHONDONTWRITEBYTECODE=1
case ${1:-} in
  clipboard)
    export PATH="/opt/rh/gcc-toolset-14/root/usr/bin:$PATH"
    gcc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined \
      -Iprotocol/plank-transport/include tests/protocol/clipboard-wire.c -o /tmp/clipboard-wire
    /tmp/clipboard-wire
    exec bash apps/host/linux/tests/clipboard/run-x11-backend.sh --negative-controls
    ;;
  vulkan) exec bash scripts/test/qualify-vulkan-loader.sh ;;
  prepare-transport|transport) ;;
  *) exit 2 ;;
esac
export CARGO_HOME=/plank/cargo PATH="/toolchain/bin:$PATH" CARGO_INCREMENTAL=0
export CARGO_TARGET_DIR="$PWD/protocol/plank-transport/target"
source scripts/build/rust-toolchain.sh
plank_require_rust "$PWD"
transport=protocol/plank-transport/Cargo.toml
udp=third_party/quinn-udp-0.5.16/Cargo.toml
proto=third_party/quinn-proto-0.11.19/Cargo.toml
if [[ $1 == prepare-transport ]]; then
  for manifest in "$transport" "$udp" "$proto"; do
    fetch=(cargo fetch --locked --target x86_64-unknown-linux-gnu --manifest-path "$manifest")
    "${fetch[@]}" --offline 2>/dev/null || "${fetch[@]}"
  done
  # This existing fixture checks the pinned digest before extracting the agent.
  python3 -c 'import runpy; runpy.run_path("scripts/test/test-metrics-telegraf.py")["test_agent"]()'
  exit 0
fi

# Do not change host sysctls. The kernel must grant both packaged requests.
python3 - <<'PY'
from pathlib import Path
import socket

with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
    for direction, key, option, requested in (
        ("receive", "net.core.rmem_max", socket.SO_RCVBUF, 4194304),
        ("send", "net.core.wmem_max", socket.SO_SNDBUF, 2097152),
    ):
        policy = Path(f"packaging/common/linux/10-plank-{direction}-buffer.conf")
        settings = [line for line in policy.read_text().splitlines() if line and not line.startswith("#")]
        if settings != [f"{key} = {requested}"]:
            raise SystemExit(f"Unexpected socket policy in {policy}")
        probe.setsockopt(socket.SOL_SOCKET, option, requested)
        granted = probe.getsockopt(socket.SOL_SOCKET, option)
        print(f"UDP {direction} requested={requested} reported={granted}")
        if granted < 2 * requested:
            raise SystemExit(f"Linux capped the packaged {direction} allowance")
PY
export CARGO_NET_OFFLINE=true RUSTC_WRAPPER=/usr/bin/sccache
export SCCACHE_DIR=/plank/objects SCCACHE_CACHE_SIZE=4G SCCACHE_SERVER_UDS=/tmp/plank.sock
sccache --start-server
trap 'sccache --show-stats && sccache --stop-server >/dev/null' EXIT
python3 scripts/build/verify-quinn-udp.py
cargo test --locked --release --manifest-path "$udp" --lib --tests
cargo test --locked --release --manifest-path "$transport" -p kyproto --lib router::dispatch_tests
cargo test --locked --release --manifest-path "$transport" --features quinn-telemetry
cargo test --locked --release --manifest-path "$transport" --features quinn-telemetry,sender-timing
cargo test --locked --release --manifest-path "$proto" --lib connection::datagrams::
python3 tests/network/test_sender_timing.py
cargo test --locked --release --manifest-path "$transport" \
  --features sender-timing,receiver-timing -p plank-transport -p kyproto --lib -- timing timed_copy_
python3 scripts/test/test-metrics-telegraf.py --telegraf "$PWD/build/metrics-telegraf/telegraf/telegraf" --release
PLANK_REQUIRE_UDP_SEND_BUFFER=1 bash scripts/test/run-plank-transport-native-ffi-loopback.sh
bash scripts/test/run-plank-transport-stalls.sh
PLANK_TRANSPORT_CARGO_FEATURES=quinn-telemetry bash scripts/test/run-plank-transport-native-loopback.sh
