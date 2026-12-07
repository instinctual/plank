#!/usr/bin/env bash
# Build diagnostic components only. The Host package has no dependency on them.
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
out=${1:?Usage: build.sh OUTPUT}
mkdir -p "$out"
out=$(cd "$out" && pwd)
read -ra cflags <<< "$(pkg-config --cflags libmutter-8 epoxy gmodule-2.0)"
read -ra libs <<< "$(pkg-config --libs libmutter-8 epoxy gmodule-2.0)"
cc=${CC:-cc}
cxx=${CXX:-c++}
flags=(-O2 -Wall -Wextra -Werror)
# meta-plugin.h generates an empty class finalizer with an unused argument.
"$cc" "${flags[@]}" -Wno-unused-parameter -std=gnu11 -shared -fPIC "${cflags[@]}" \
    "$src/plugin.c" "$src/scene.c" -o "$out/fixture.so" "${libs[@]}"
"$cxx" "${flags[@]}" -std=c++17 "$src/verify.cpp" -o "$out/verify-fixture"
"$cc" "${flags[@]}" -std=gnu11 "$src/x11-scene.c" -o "$out/x11-scene" -lX11

cuda=${PLANK_PROBE_CUDA_ROOT:-}
if [[ -z $cuda ]]; then
    temp=$(mktemp -d)
    trap 'rm -rf -- "$temp"' EXIT
    archive=cuda_cudart-linux-x86_64-13.2.86-archive
    curl -fsSL --retry 2 "https://developer.download.nvidia.com/compute/cuda/redist/cuda_cudart/linux-x86_64/$archive.tar.xz" -o "$temp/cudart.tar.xz"
    (cd "$temp" && echo 'd6be2b3546fa93e5dec9e3d118d31f9540d0b7af5319ee3c6726f202dfc5b5d4  cudart.tar.xz' | sha256sum -c - && tar -xJf cudart.tar.xz)
    cuda="$temp/$archive"
fi
cuda_flags=(-DPLANK_PROBE_CUDA -I"$cuda/include")
cuda_libs=(-L"$cuda/lib/stubs" -L"$cuda/lib64/stubs" -lcuda)
"$cc" "${flags[@]}" -Wno-unused-parameter -std=gnu11 -shared -fPIC "${cflags[@]}" "${cuda_flags[@]}" \
    "$src/plugin.c" "$src/scene.c" "$src/gpu.c" -o "$out/cuda.so" "${libs[@]}" "${cuda_libs[@]}"
nvcodec="$src/../../../apps/host/linux/third-party/build-deps/third-party/FFmpeg/nv-codec-headers/include"
"$cxx" "${flags[@]}" -std=c++17 "${cuda_flags[@]}" -I"$nvcodec" "$src/verify.cpp" "$src/encode.cpp" \
    -o "$out/verify-cuda" "${cuda_libs[@]}" -ldl
install -m 0755 "$src/run.py" "$out/run.py"
(cd "$out" && sha256sum fixture.so cuda.so verify-fixture verify-cuda x11-scene run.py > SHA256SUMS)
# Exercise the packaged Shell entry points and exact Host-side IPC and allocation code.
root=$(cd "$src/../../.." && pwd)
native="$root/apps/host/linux/src/platform/linux/native10"
bash "$root/scripts/build/build-native10-extension.sh" "$out" "$cuda/include"
"$cc" "${flags[@]}" -Wno-unused-parameter -std=gnu11 -shared -fPIC "${cflags[@]}" \
    "$src/session-fixture.c" "$src/scene.c" -L"$out" -Wl,-rpath,'$ORIGIN' -lplank-capture \
    -o "$out/session-fixture.so" "${libs[@]}"
obj=$(mktemp -d "$out/obj.XXXXXXXX")
for unit in wire receiver gpu; do
    "$cc" "${flags[@]}" -std=gnu11 -I"$cuda/include" -I"$native" -c "$native/$unit.c" -o "$obj/$unit.o"
done
"$cxx" "${flags[@]}" -std=c++17 -I"$cuda/include" -I"$native" -I"$nvcodec" \
    "$src/session-check.cpp" "$src/encode.cpp" "$obj"/{wire,receiver,gpu}.o \
    -o "$out/session-check" "${cuda_libs[@]}" -ldl
rm -- "$obj"/{wire,receiver,gpu}.o
rmdir -- "$obj"
(cd "$out" && sha256sum libplank-capture.so PlankCapture-1.0.typelib session-fixture.so session-check >> SHA256SUMS)
