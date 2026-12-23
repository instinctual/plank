#!/usr/bin/env bash
# Inside the disposable build container. Only this product's scratch space is mounted.
set -euo pipefail
test -f /run/.containerenv
umask 022
cd /plank/source
role=${1:?linux-host or linux-client}
export PLANK_SOURCE_ROOT=$PWD PLANK_CANONICAL_ROOT=$PWD PLANK_WORK_ROOT=/plank/work
export PLANK_DEP_ROOT=/plank/deps PLANK_ARTIFACT_ROOT=/plank/packages PLANK_PACKAGE_ROOT=/plank/packages
export PLANK_CARGO_ROOT=/plank/deps/cargo PLANK_RUSTUP_ROOT=/plank/deps/rustup
export CARGO_HOME=$PLANK_CARGO_ROOT RUSTUP_HOME=$PLANK_RUSTUP_ROOT
export PATH="$CARGO_HOME/bin:$PATH" PYTHONDONTWRITEBYTECODE=1 TAR_OPTIONS=--no-same-owner
export GITHUB_STEP_SUMMARY=/plank/summary.md
: > "$GITHUB_STEP_SUMMARY"
export PLANK_CI_DEVELOPMENT=false PLANK_LOCAL_CONTAINER="$role"
if [[ $2 == dev ]]; then export PLANK_CI_DEVELOPMENT=true; fi
python3 scripts/build/local/prepare-deps.py "$role"
export SCCACHE_DIR=/plank/cache/objects SCCACHE_CACHE_SIZE=12G SCCACHE_SERVER_UDS=/tmp/plank.sock
export SCCACHE_IDLE_TIMEOUT=0 CARGO_INCREMENTAL=0
case $role in
  linux-host)
    # Use the same pinned, checksum-verified installer as the hosted fallback.
    export RUSTC_WRAPPER=/plank/cache/compiler-tools/sccache
    if [[ ! -x "$RUSTC_WRAPPER" ]] || ! python3 -c '
import os, runpy, subprocess
cache = runpy.run_path("scripts/ci/host-object-cache.py")
assert subprocess.check_output([os.environ["RUSTC_WRAPPER"], "--version"], text=True).strip() == "sccache " + cache["SCCACHE_VERSION"]'; then
      python3 -c 'import pathlib,runpy; runpy.run_path("scripts/ci/host-object-cache.py")["install"](pathlib.Path("/plank/cache"))'
    fi
    export CMAKE_C_COMPILER_LAUNCHER="$RUSTC_WRAPPER" CMAKE_CXX_COMPILER_LAUNCHER="$RUSTC_WRAPPER"
    export CMAKE_CUDA_COMPILER_LAUNCHER="$RUSTC_WRAPPER"
    ;;
  linux-client)
    export RUSTC_WRAPPER=/usr/bin/sccache HOST_CC=/usr/bin/gcc HOST_CXX=/usr/bin/g++
    export QT_QPA_PLATFORM=offscreen
    mkdir /tmp/compilers
    for c in cc c++ gcc g++; do ln -s "$PWD/scripts/ci/cached-compiler.sh" "/tmp/compilers/$c"; done
    export PATH="/tmp/compilers:$PATH"
    ;;
  *) exit 2 ;;
esac
"$RUSTC_WRAPPER" --start-server
trap '"$RUSTC_WRAPPER" --show-stats && "$RUSTC_WRAPPER" --stop-server >/dev/null' EXIT
bash scripts/ci/build.sh "$role"
