#!/usr/bin/env bash
# Build the Rocky 9 GNOME Shell module without loading it into the build desktop.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
out=${1:?usage: build-native10-extension.sh OUTPUT}
gpu_include=${2:-/usr/local/cuda/include}
mkdir -p "$out"
native="$root/apps/host/linux/src/platform/linux/native10"
pkg="$root/packaging/host/linux/native10"
read -ra cflags <<< "$(pkg-config --cflags libmutter-8 epoxy gio-unix-2.0)"
read -ra libs <<< "$(pkg-config --libs libmutter-8 epoxy gio-unix-2.0)"
mutter_lib=$(pkg-config --variable=libdir libmutter-8)/mutter-8
"${CC:-cc}" -std=gnu11 -O2 -Wall -Wextra -Werror -shared -fPIC \
    "${cflags[@]}" -I"$gpu_include" "$native/shell.c" "$native/gpu.c" "$native/wire.c" \
    -o "$out/libplank-capture.so" -Wl,-z,defs,-z,relro,-z,now -Wl,-rpath,"$mutter_lib" "${libs[@]}" -ldl
g-ir-compiler --includedir="$(pkg-config --variable=girdir libmutter-8)" \
    "$pkg/PlankCapture-1.0.gir" -o "$out/PlankCapture-1.0.typelib"
