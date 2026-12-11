#!/bin/bash
# Unsigned desktop jobs only. The compiler store excludes tools and build trees.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted &&
   ${PLANK_CI_SIGNED:-false} != true && $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 2
tools="$PLANK_WORK_ROOT/compiler-tools"
binary="$tools/sccache"
case ${1:?operation required} in
  prepare)
    product=${2:?host or client required}
    case $product in
      host) floor=$PLANK_MACOS_HOST_MIN_OS ;;
      client) floor=26.7 ;;
      *) exit 2 ;;
    esac
    archive=sccache-v0.19.0-aarch64-apple-darwin
    mkdir "$tools"
    cd "$tools"
    curl -fsSL --retry 3 --max-time 90 \
        "https://github.com/mozilla/sccache/releases/download/v0.19.0/$archive.tar.gz" -o tool.tar.gz
    echo 'a35a0b7d622618774bc1bb8102d72562dfb21e619f88b153b370d7f89bc286af  tool.tar.gz' | shasum -a 256 -c -
    tar -xzf tool.tar.gz --strip-components 1 "$archive/sccache"
    [[ $("$binary" --version) == 'sccache 0.19.0' ]]
    identity=$({
        echo "$floor"
        echo "$PLANK_SOURCE_ROOT"
        echo "$PLANK_WORK_ROOT"
        xcodebuild -version
        xcrun --sdk macosx --show-sdk-build-version
        xcrun clang --version
        shasum -a 256 "$PLANK_SOURCE_ROOT/scripts/ci/macos-object-cache.sh" "$PLANK_SOURCE_ROOT/rust-toolchain.toml"
    } | shasum -a 256 | cut -d ' ' -f 1)
    cache="$PLANK_WORK_ROOT/mac-compiler-cache"
    echo "prefix=plank-macos-$product-compiler-v1-$identity-" >> "$GITHUB_OUTPUT"
    echo "path=$cache" >> "$GITHUB_OUTPUT"
    for driver in clang clang++; do
        printf '#!/bin/bash\nexec "%s" "%s" "$@"\n' "$binary" "$(xcrun --find "$driver")" > "$driver"
        chmod +x "$driver"
    done
    {
        echo "SCCACHE_DIR=$cache"
        echo "SCCACHE_CACHE_SIZE=512M"
        echo "SCCACHE_SERVER_UDS=$PLANK_WORK_ROOT/sccache.sock"
        echo "SCCACHE_IDLE_TIMEOUT=0"
        echo "RUSTC_WRAPPER=$binary"
        echo "CARGO_INCREMENTAL=0"
        echo "PLANK_QMAKE_COMPILER_CACHE=$tools"
    } >> "$GITHUB_ENV"
    ;;
  verify)
    cd "$tools"
    echo '#include "value.h"' > probe.cpp
    echo 'int probe() { return VALUE; }' >> probe.cpp
    echo '#define VALUE 1' > value.h
    ./clang++ -c probe.cpp -o first.o
    ./clang++ -c probe.cpp -o second.o
    cmp first.o second.o
    "$binary" --show-stats | awk '/^Cache hits +[0-9]+$/ { hits=$3 } END {exit !(hits>0)}'
    echo '#define VALUE 2' > value.h
    ./clang++ -c probe.cpp -o changed.o
    if cmp -s first.o changed.o; then
        echo 'Changed header reused a stale object' >&2
        exit 1
    fi
    "$binary" --zero-stats
    ;;
  report)
    "$binary" --show-stats | tee "$tools/stats.txt"
    "$binary" --stop-server
    {
        echo '### Unsigned Mac compiler cache'
        echo '```'
        cat "$tools/stats.txt"
        echo '```'
    } >> "$GITHUB_STEP_SUMMARY"
    ;;
  *) exit 2 ;;
esac
