#!/usr/bin/env bash
# Test the exact desktop library linked into the candidate. No network or devices.
set -euo pipefail
root=${1:?source root}
client=${2:?desktop client}
library=${3:?streaming-core archive}
out=${4:?test output}
mkdir -p "$out"
core=$client/streaming-core
flags=(-Wall -Wextra -Werror -Wno-unused-parameter -DNDEBUG -I"$core/src" -I"$root/protocol/plank-transport/include")
runner=(env)
if [[ $(uname -s) == Darwin ]]; then
    flags+=(-arch arm64 "-mmacosx-version-min=${MACOSX_DEPLOYMENT_TARGET:?}")
else
    runner=(timeout 30)
fi

run_fixture() {
    local name=$1 source=$2
    shift 2
    cc -std=gnu11 "${flags[@]}" "$source" "$library" "$@" -lpthread -lm -o "$out/$name"
    "${runner[@]}" "$out/$name"
}

for name in native-input-bounds native-input-backpressure native-input-wire queue-ownership control-recovery; do
    run_fixture "$name" "$core/tests/$name.c"
done
run_fixture session-wire "$root/tests/session/native-input-wire.c"
if [[ $(uname -s) == Linux ]]; then
    run_fixture native-input-replacement "$core/tests/native-input-replacement.c" -Wl,--wrap=LbqPollQueueElementIf
fi
c++ -std=c++17 "${flags[@]}" "$core/tests/desktop-frames.cpp" "$library" -lpthread -lm -o "$out/desktop-frames"
"${runner[@]}" "$out/desktop-frames"

# The failure-injection fixture supplies its own media boundaries.
cc -std=gnu11 "${flags[@]}" "$root/tests/session/native-optional-services.c" -lpthread -o "$out/optional-services"
"${runner[@]}" "$out/optional-services"
