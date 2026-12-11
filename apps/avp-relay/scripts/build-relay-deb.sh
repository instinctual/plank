#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Run in a Debian/Ubuntu build environment; always package a clean Git snapshot.
set -euo pipefail
relay_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$relay_root"
repo_root=$(git rev-parse --show-toplevel)
source_path=$(git rev-parse --show-prefix)
source_path=${source_path%/}
source_status=$(git status --porcelain -- .)
if [[ -n $source_status ]]; then
    echo 'Commit the source changes before building a package.' >&2
    exit 1
fi
command -v dpkg-buildpackage >/dev/null
architecture=$(dpkg-architecture -qDEB_HOST_ARCH)
if [[ $architecture != "$(dpkg-architecture -qDEB_BUILD_ARCH)" ]]; then
    echo 'Use a native builder so package tests execute on the target architecture.' >&2
    exit 2
fi
# Include the userspace baseline: packages built on newer distributions may
# require newer libc/Python even when the CPU architecture is identical.
source /etc/os-release
build_platform="${ID}-${VERSION_ID}/${architecture}"
jobs=${PLANK_BUILD_JOBS:-4}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || { echo 'Invalid PLANK_BUILD_JOBS' >&2; exit 2; }
source_commit=$(git rev-parse HEAD)
package_version=$(dpkg-parsechangelog -SVersion)
release_version=$(cat VERSION)
if [[ ! $release_version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ||
      $package_version != "$release_version" ]]; then
    echo 'debian/changelog must match VERSION exactly, without a branch suffix or build counter.' >&2
    exit 2
fi
build_root=${PLANK_DEB_BUILD_ROOT:-"$relay_root/build/deb"}
mkdir -p "$build_root/dependencies" "$relay_root/artifacts/deb"
build_root=$(cd "$build_root" && pwd)
archive="$build_root/dependencies/libsodium-1.0.22.tar.gz"
if [[ ! -f "$archive" ]]; then
    curl --fail --location --proto '=https' --tlsv1.2 \
        https://github.com/jedisct1/libsodium/releases/download/1.0.22-RELEASE/libsodium-1.0.22.tar.gz \
        -o "$archive.partial"
    mv "$archive.partial" "$archive"
fi
printf '%s  %s\n' adbdd8f16149e81ac6078a03aca6fc03b592b89ef7b5ed83841c086191be3349 "$archive" | sha256sum -c -
stage=$(mktemp -d "$build_root/package.XXXXXX")
mkdir "$stage/source"
# Archive tracked files at one PLANK commit. The drawing sources and shared
# fixtures are part of this subtree, including on an offline source checkout.
git -C "$repo_root" archive "$source_commit" -- "$source_path" |
    tar -x --strip-components=2 -C "$stage/source"
mkdir -p "$stage/source/debian/vendor"
cp "$archive" "$stage/source/debian/vendor/"
drawing_archive=$(git -C "$repo_root" archive "$source_commit" -- "$source_path/drawing" | sha256sum)
pairing_archive=$(git -C "$repo_root" archive "$source_commit" -- "$source_path/shared/pairing" | sha256sum)
python3 - "$stage/source/debian/vendor/drawing-source.json" "$source_commit" "$source_path" "${drawing_archive%% *}" "${pairing_archive%% *}" <<'RECEIPT'
import json
from pathlib import Path
import sys

receipt, commit, root, drawing, pairing = sys.argv[1:]
Path(receipt).write_text(json.dumps({"commit": commit, "path": root + "/drawing", "archive_sha256": drawing,
                                    "shared_pairing": {"path": root + "/shared/pairing", "archive_sha256": pairing},
                                    "license": "GPL-3.0-or-later"}, indent=2) + "\n")
RECEIPT
(
    cd "$stage/source"
    dpkg-buildpackage --build=binary --no-sign --jobs-force="$jobs"
)
shopt -s nullglob
packages=("$stage/"*.deb "$stage/"*.ddeb)
if [[ ${#packages[@]} != 1 || ${packages[0]:-} != "$stage/plank-avp-relay_${package_version}_${architecture}.deb" ]]; then
    echo 'Expected exactly one relay installer and no debug-symbol packages.' >&2
    exit 1
fi
mkdir "$stage/install-test"
dpkg-deb --extract "${packages[0]}" "$stage/install-test"
python3 "$stage/source/tests/installed_relay_smoke.py" "$stage/install-test"
destination="$relay_root/artifacts/deb/$package_version/$build_platform"
mkdir -p "$destination"
cp "${packages[0]}" "$stage/"*.{buildinfo,changes} "$destination/"
printf '%s\n' "$source_commit" > "$destination/source-commit.txt"
python3 - "$destination" "$source_commit" "$architecture" "$package_version" "$stage/source/debian/vendor/drawing-source.json" <<'PY'
import json
import platform
import subprocess
import sys
from pathlib import Path

destination, commit, architecture, package_version, drawing_receipt = sys.argv[1:]
metadata = {
    "source_commit": commit,
    "drawing_source": json.loads(Path(drawing_receipt).read_text()),
    "architecture": architecture,
    "machine": platform.machine(),
    "os_release": Path("/etc/os-release").read_text(),
    "compiler": subprocess.check_output(["cc", "--version"], text=True).splitlines()[0],
    "package_version": package_version,
    "validation": ["libsodium make check", "managed ctest", "raw drawing ctest", "extracted package smoke"],
}
Path(destination, "provenance.json").write_text(json.dumps(metadata, indent=2) + "\n")
PY
(cd "$destination" && sha256sum *.{deb,buildinfo,changes} source-commit.txt provenance.json > SHA256SUMS)
installer="plank-avp-relay_${package_version}_${architecture}.deb"
printf 'Installer: %s\nPackage artifacts: %s\nBuild source: %s\n' \
    "$destination/$installer" "$destination" "$stage/source"
