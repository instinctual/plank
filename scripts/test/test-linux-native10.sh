#!/usr/bin/env bash
# Pure production-header fixtures; no X server, CUDA device or capture claims.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
output=${1:?Usage: test-linux-native10.sh OUTPUT}
mkdir -p "$output"
python3 "$root/tests/packaging/test-native10-session-enable.py"
header_root="$root/apps/host/linux/third-party/build-deps/third-party/FFmpeg/nv-codec-headers/include"
test -f "$header_root/ffnvcodec/dynlink_cuda.h"
flags=(-std=c++17 -O2 -pthread -Wall -Wextra -Werror -I"$root/apps/host/linux" -I"$header_root")
if [[ ${PLANK_NATIVE10_SANITIZERS:-0} == 1 ]]; then
    flags+=(-fsanitize=address,undefined -fno-omit-frame-pointer)
fi
"${CXX:-c++}" "${flags[@]}" -I"$root/protocol/plank-transport/include" \
    "$root/tests/video/nvenc-profile-probe.cpp" -o "$output/nvenc-profile-probe"
"$output/nvenc-profile-probe"
for fixture in capture registration pool cuda-driver handoff; do
    "${CXX:-c++}" "${flags[@]}" "$root/tests/video/native10/$fixture.cpp" -o "$output/$fixture"
    "$output/$fixture"
done
"${CXX:-c++}" "${flags[@]}" "$root/tests/video/nvenc-multipass.cpp" -o "$output/nvenc-multipass"
packaged_multipass=$(python3 - "$root/packaging/host/linux/config/plank-host.conf" <<'PY'
import configparser
import sys

config = configparser.ConfigParser(interpolation=None)
with open(sys.argv[1], encoding="utf-8") as source:
    config.read_file(source)
if config["nvenc-encoder"].getint("nvenc_vbv_increase") != 250:
    sys.exit("Packaged Host NVENC VBV increase must be 250")
print(config["nvenc-encoder"]["nvenc_twopass"])
PY
)
"$output/nvenc-multipass" "$packaged_multipass"
"${CXX:-c++}" "${flags[@]}" -DNVENC_NAMESPACE=nvenc13 -DNVENC_SDK_VERSION=1300 \
    "$root/tests/video/nvenc-live-bitrate.cpp" -o "$output/nvenc-live-bitrate"
"$output/nvenc-live-bitrate"
native="$root/apps/host/linux/src/platform/linux/native10"
cflags=(-std=gnu11 -O2 -Wall -Wextra -Werror)
if [[ ${PLANK_NATIVE10_SANITIZERS:-0} == 1 ]]; then
    cflags+=(-fsanitize=address,undefined -fno-omit-frame-pointer)
fi
"${CC:-cc}" "${cflags[@]}" -I"$native" "$native/wire.c" "$root/tests/video/native10/wire.c" -o "$output/wire"
"$output/wire"
"${CC:-cc}" "${cflags[@]}" -I"$native" "$native/receiver.c" "$native/wire.c" \
    "$root/tests/video/native10/receiver.c" -o "$output/receiver"
"$output/receiver"
