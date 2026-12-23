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
export PATH="$CARGO_HOME/bin:$PATH" PYTHONDONTWRITEBYTECODE=1 LANG=C.UTF-8
export GITHUB_STEP_SUMMARY=/plank/summary.md
: > "$GITHUB_STEP_SUMMARY"
export PLANK_CI_DEVELOPMENT=false PLANK_LOCAL_CONTAINER="$role"
if [[ $2 == dev ]]; then
  export PLANK_CI_DEVELOPMENT=true PLANK_WORK_ROOT=/plank/development
  bash scripts/ci/require-development.sh
  mkdir -p "$PLANK_WORK_ROOT"
fi
TAR_OPTIONS=--no-same-owner python3 scripts/build/local/prepare-deps.py "$role"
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
    if [[ $2 != dev ]]; then
      # Headless Mutter needs a system bus and logind. Never expose the VM's bus.
      mkdir -p /run/dbus
      dbus-uuidgen --ensure
      dbus-daemon --system --fork --nopidfile
      python3 -m dbusmock --system -t logind >/tmp/logind.log 2>&1 &
      gdbus wait --system --timeout 12 org.freedesktop.login1 || { cat /tmp/logind.log; exit 1; }
    fi
    mkdir /tmp/compilers
    for c in cc c++ gcc g++; do ln -s "$PWD/scripts/ci/cached-compiler.sh" "/tmp/compilers/$c"; done
    export PATH="/tmp/compilers:$PATH"
    ;;
  *) exit 2 ;;
esac
"$RUSTC_WRAPPER" --start-server
trap '"$RUSTC_WRAPPER" --show-stats && "$RUSTC_WRAPPER" --stop-server >/dev/null' EXIT
if [[ $2 == dev ]]; then
  stamp="$PLANK_WORK_ROOT/last-success"
  if python3 scripts/build/local/incremental.py "$role" "$stamp" "${PLANK_TOOLCHAIN_ID:?}"; then
    rm -f "$stamp"
    echo 'Incremental development compile only'
    export CARGO_NET_OFFLINE=true
    source scripts/build/build-paths.sh
    if [[ $role == linux-client ]]; then
      build="$PLANK_WORK_ROOT/client-build"
      plank_build_path_flags "$PWD" "$build"
      plank_native_dependency_flags
      export PKG_CONFIG_PATH="$PLANK_DEP_ROOT/client-ffmpeg/install/lib/pkgconfig"
      export LD_LIBRARY_PATH="$PLANK_DEP_ROOT/client-ffmpeg/install/lib"
      make -C "$build" -j"$PLANK_BUILD_JOBS"
      timeout 20 "$build/app/plank-client" --version
    else
      build="$PLANK_WORK_ROOT/host-build"
      plank_build_path_flags "$PWD" "$build"
      plank_native_dependency_flags
      cmake --build "$build" --parallel "$PLANK_BUILD_JOBS" --target sunshine plank-pam-broker plank-host-supervisor
      test -x "$build/plank-host"
    fi
  else
    rm -rf -- /plank/development
    mkdir /plank/development
    bash scripts/ci/build.sh "$role"
  fi
  printf '%s %s\n' "$(git rev-parse HEAD)" "$PLANK_TOOLCHAIN_ID" > "$stamp"
else
  bash scripts/ci/build.sh "$role"
fi
