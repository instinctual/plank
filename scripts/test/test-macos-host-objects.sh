#!/bin/bash
# Run after the C++ probe resets the unsigned Host's compiler counters.
set -euo pipefail
source scripts/build/macos-host-target.sh
source scripts/build/macos-host-objects.sh
plank_macos_host_target
scratch="$PLANK_WORK_ROOT/objc-cache-check"
binary="${PLANK_QMAKE_COMPILER_CACHE:?}/sccache"
mkdir "$scratch"
cd "$scratch"
cat > probe.m <<'EOF'
#include "value.h"
#ifndef __OBJC__
#error Objective-C required
#endif
int probe(void) { return VALUE; }
EOF
printf '#define VALUE 1\n' > value.h
for name in first second changed; do
    if [[ $name == changed ]]; then printf '#define VALUE 2\n' > value.h; fi
    plank_macos_compile_objects "$scratch/$name" -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
        -fobjc-arc -O2 -- probe.m
done
cmp first/0-probe.m.o second/0-probe.m.o
if cmp -s first/0-probe.m.o changed/0-probe.m.o; then
    echo "Objective-C reused a stale header" >&2
    exit 1
fi
"$binary" --show-stats | awk '/^Cache hits +[0-9]+$/ { hits=$3 } END {exit !(hits>0)}'
"$binary" --zero-stats
echo "Objective-C cache hit and header invalidation verified"
