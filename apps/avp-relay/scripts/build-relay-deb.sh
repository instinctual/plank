#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Run in a Debian/Ubuntu build environment; always package a clean Git snapshot.
set -euo pipefail
relay_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$relay_root"
repo_root=$(git rev-parse --show-toplevel)
source_path=$(git rev-parse --show-prefix)
source_path=${source_path%/}
source_status=$(git status --porcelain -- . "$repo_root/packaging/VERSION" "$repo_root/packaging/PlankVersion.cmake")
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
package_version=$(git show "$source_commit:packaging/VERSION")
if [[ ! $package_version =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]; then
    echo 'Invalid PLANK version in packaging/VERSION' >&2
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
# Keep the repository paths for the CMake reader and the installed version file.
git -C "$repo_root" archive "$source_commit" -- "$source_path" packaging/VERSION packaging/PlankVersion.cmake |
    tar -x -C "$stage"
source_dir="$stage/$source_path"
output_dir=$(dirname "$source_dir")
release_date=$(git show -s --format=%aD "$source_commit")
sed -e "s/@VERSION@/$package_version/" -e "s/@DATE@/$release_date/" \
    "$source_dir/debian/changelog.in" > "$source_dir/debian/changelog"
test "$(dpkg-parsechangelog -l"$source_dir/debian/changelog" -SVersion)" = "$package_version"
mkdir -p "$source_dir/debian/vendor"
cp "$archive" "$source_dir/debian/vendor/"
drawing_archive=$(git -C "$repo_root" archive "$source_commit" -- "$source_path/drawing" | sha256sum)
pairing_archive=$(git -C "$repo_root" archive "$source_commit" -- "$source_path/shared/pairing" | sha256sum)
python3 - "$source_dir/debian/vendor/drawing-source.json" "$source_commit" "$source_path" "${drawing_archive%% *}" "${pairing_archive%% *}" <<'RECEIPT'
import json
from pathlib import Path
import sys

receipt, commit, root, drawing, pairing = sys.argv[1:]
Path(receipt).write_text(json.dumps({"commit": commit, "path": root + "/drawing", "archive_sha256": drawing,
                                    "shared_pairing": {"path": root + "/shared/pairing", "archive_sha256": pairing},
                                    "license": "GPL-3.0-or-later"}, indent=2) + "\n")
RECEIPT
(
    cd "$source_dir"
    dpkg-buildpackage --build=binary --no-sign --jobs-force="$jobs"
)
shopt -s nullglob
packages=("$output_dir/"*.deb "$output_dir/"*.ddeb)
if [[ ${#packages[@]} != 1 || ${packages[0]:-} != "$output_dir/plank-avp-relay_${package_version}_${architecture}.deb" ]]; then
    echo 'Expected exactly one relay installer and no debug-symbol packages.' >&2
    exit 1
fi
mkdir "$stage/install-test"
dpkg-deb --extract "${packages[0]}" "$stage/install-test"
python3 "$source_dir/tests/installed_relay_smoke.py" "$stage/install-test"
destination="$relay_root/artifacts/deb/$package_version/$build_platform"
mkdir -p "$destination"
cp "${packages[0]}" "$output_dir/"*.{buildinfo,changes} "$destination/"
printf '%s\n' "$source_commit" > "$destination/source-commit.txt"
python3 - "$destination" "$source_commit" "$architecture" "$package_version" "$source_dir/debian/vendor/drawing-source.json" <<'PY'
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
    "$destination/$installer" "$destination" "$source_dir"
