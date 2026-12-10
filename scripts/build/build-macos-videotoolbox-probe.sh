#!/usr/bin/env bash
# Build a headless decoder probe with the already-qualified Client FFmpeg.
set -euo pipefail
: "${PLANK_SOURCE_ROOT:?}" "${PLANK_WORK_ROOT:?}" "${PLANK_DEP_ROOT:?}"
source "$PLANK_SOURCE_ROOT/scripts/build/macos-client-target.sh"
plank_macos_client_target
prefix="$PLANK_DEP_ROOT/macos-client/install"
output="$PLANK_WORK_ROOT/videotoolbox-probe"
mkdir -p "$output"
export PKG_CONFIG_PATH="$prefix/lib/pkgconfig"
test "$("$prefix/bin/pkg-config" --modversion libavcodec)" = 63.1.103
xcrun clang++ -std=c++17 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
    -I"$prefix/include" "$PLANK_SOURCE_ROOT/tests/video/macos-videotoolbox-decode.mm" \
    -L"$prefix/lib" -lavformat -lavcodec -lavutil -framework VideoToolbox -framework CoreVideo \
    -o "$output/plank-vt-decode"

# Preserve the exact dependency bytes. The standalone probe uses DYLD_LIBRARY_PATH.
python3 - "$output" "$prefix/lib" <<'PY'
from pathlib import Path
import shutil
import subprocess
import sys

output, lib = map(Path, sys.argv[1:])
pending = [output / 'plank-vt-decode']
while pending:
    lines = subprocess.check_output(['otool', '-L', str(pending.pop())], text=True).splitlines()
    for line in lines[1:]:
        name = line.strip().split(' (compatibility version', 1)[0]
        if name.startswith(('/usr/lib/', '/System/Library/')):
            continue
        if not name.startswith((str(lib) + '/', '@rpath/', '@loader_path/')):
            raise SystemExit(f'Unexpected non-system dependency: {name}')
        dest = output / Path(name).name
        if not dest.exists():
            shutil.copyfile(lib / dest.name, dest)
            pending.append(dest)
PY
git -C "$PLANK_SOURCE_ROOT" rev-parse HEAD > "$output/source.txt"
(cd "$output" && shasum -a 256 plank-vt-decode *.dylib source.txt > SHA256SUMS)
