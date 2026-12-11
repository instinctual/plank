#!/usr/bin/env bash

set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)

# Both fork histories are part of this repository. A complete clone can also
# verify their lineage; a shallow checkout can still verify the installed tree.
verify_tree() {
  local path=$1
  [[ $(git -C "$repo_root" cat-file -t "HEAD:$path") == tree ]] &&
    [[ ! -e "$repo_root/$path/.git" ]] &&
    git -C "$repo_root" diff --quiet HEAD -- "$path" || {
      echo "Missing or modified PLANK source: $path" >&2
      return 1
    }
}

for path in apps/host/linux apps/client third_party/kyber-kymux \
    apps/host/linux/third-party/libvirtualhid apps/host/linux/third-party/build-deps \
    apps/client/streaming-core; do
  verify_tree "$path"
done
if [[ $(git -C "$repo_root" rev-parse --is-shallow-repository) == false ]]; then
  git -C "$repo_root" merge-base --is-ancestor f9d8004bde88574d92090338fbed8cd06e7980aa HEAD
  git -C "$repo_root" merge-base --is-ancestor 197400ba4a81dd991ad1bb55a0207a504b3e8902 HEAD
fi
python3 "$repo_root/scripts/test/check-host-protocol-headers.py" "$repo_root/protocol/plank-transport/include"

submodules=$(git -C "$repo_root" submodule status --recursive)
if grep -Eq '^[+U-]' <<< "$submodules"; then
  echo "One or more nested submodules are not at their recorded commit" >&2
  exit 1
fi

echo "upstream_baselines=pass"
