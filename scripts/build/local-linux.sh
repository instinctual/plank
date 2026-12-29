#!/usr/bin/env bash
# Trusted, operator-invoked builds. Never attach this machine to public PRs.
set -euo pipefail
umask 077
usage() {
  echo 'Usage: scripts/build/local-linux.sh {host|client|relay-amd64|relay-arm64} {dev|candidate|release|verify|prepare}'
  echo '       scripts/build/local-linux.sh client candidate --quick'
  echo 'dev includes changes to tracked files and produces no installer. Stage new files first.'
}
case ${1:-} in
  -h|--help) usage; exit 0 ;;
  host|client) product=linux-$1 ;;
  relay-amd64|relay-arm64) product=$1 ;;
  *) usage >&2; exit 2 ;;
esac
mode=${2:-dev}
case $mode in dev|candidate|release|verify|prepare) ;; *) usage >&2; exit 2 ;; esac
[[ $EUID != 0 && -z ${GITHUB_ACTIONS:-} ]] || exit 2
quick=0
if (( $# > 2 )); then
  [[ $# == 3 && $product == linux-client && $mode == candidate && $3 == --quick ]] || exit 2
  quick=1
fi
if [[ $product == relay-* && $mode == dev ]]; then usage >&2; exit 2; fi
root=$(cd "$(dirname "$0")/../.." && pwd -P)
cd "$root"
if [[ -f $HOME/.config/plank-builder/paths.env ]]; then
  source "$HOME/.config/plank-builder/paths.env"
fi
: "${PLANK_LOCAL_ROOT:?Set PLANK_LOCAL_ROOT to the dedicated local builder directory}"
store=$(realpath -e "$PLANK_LOCAL_ROOT")
[[ $store != / && -O $store && $store != "$root" && $store != *[[:space:]:]* ]] || exit 2
case $(stat -f -c %T "$store") in xfs|ext2/ext3|btrfs) ;; *) echo 'Local build storage required.' >&2; exit 2 ;; esac
[[ -f $store/.plank1-builder && -O $store/.plank1-builder && ! -L $store/work && ! -L $store/work/$product ]] || {
  echo 'Use the dedicated workspace created during provisioning.' >&2; exit 2;
}
jobs=${PLANK_BUILD_JOBS:-8}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || exit 2
if [[ $mode != prepare && $product == linux-* ]]; then
  for direction in receive send; do
    read -r key _ value < <(grep '^net.core.' "packaging/common/linux/10-plank-$direction-buffer.conf")
    [[ $key =~ ^net\.core\.[rw]mem_max$ && $value =~ ^[0-9]+$ ]] || exit 1
    if (( $(<"/proc/sys/${key//.//}") < value )); then
      echo "Builder requires $key >= $value for transport qualification." >&2
      exit 1
    fi
  done
fi
branch=$(git symbolic-ref --quiet --short HEAD || true)
sha=$(git rev-parse HEAD)
case $mode in
  candidate) [[ $branch =~ ^[a-z0-9][a-z0-9-]*$ && $branch != main ]] || {
      echo 'A candidate needs a lowercase feature branch.' >&2; exit 2; } ;;
  release) [[ $branch == main && $(git ls-remote origin refs/heads/main | cut -f1) == "$sha" ]] || {
      echo 'Release builds require the current pushed main.' >&2; exit 2; } ;;
  dev) branch=dev-local ;;
  verify) branch=local-verification ;;
esac
if (( quick )); then
  case $branch in main|release|release-*|dev-local|local-verification) exit 2 ;; esac
  echo 'Quick Ubuntu candidate for testing only. Full verification is required before distribution.'
fi
if [[ $mode != dev && -n $(git status --porcelain --ignore-submodules=none) ]]; then
  echo 'Commit the changes before preparing a package or a toolchain.' >&2
  exit 2
fi
if [[ $mode == dev && -n $(git ls-files --others --exclude-standard) ]]; then
  echo 'Stage new files before a development build.' >&2; exit 2
fi
mkdir -p "$store"/{work,logs,cache}
exec 8>"$store/$product.lock"
flock -n 8 || { echo "$product is already building." >&2; exit 1; }
if [[ ! -O ${XDG_RUNTIME_DIR:-/} ]]; then
  export XDG_RUNTIME_DIR=/run/user/$(id -u)
  if [[ ! -O $XDG_RUNTIME_DIR ]]; then
    export XDG_RUNTIME_DIR="$store/runtime"
    mkdir -p -m 700 "$XDG_RUNTIME_DIR"
  fi
fi
unset DBUS_SESSION_BUS_ADDRESS
pod() {
  podman --root "$store/cache/overlay-store" --runroot "$store/run-overlay" \
    --cgroup-manager=cgroupfs --storage-driver=overlay \
    --storage-opt=overlay.mount_program=/usr/bin/fuse-overlayfs "$@"
}
arch=amd64
case $product in
  linux-host) base=docker.io/rockylinux/rockylinux@sha256:53f4c6dcb34e1403bd93207351f0af9a593610faeb7165cb8a037346765199b0 ;;
  relay-arm64) arch=arm64; base=docker.io/library/debian@sha256:419b787bd9e8f8f0228a16dfcac9bf92cdeb73516777577dd78d8d2525af146c ;;
  *) base=docker.io/library/ubuntu@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd ;;
esac
run=(--group-add keep-groups --cgroups=disabled --arch "$arch" --shm-size=1g
     --tmpfs /tmp:rw,exec,nosuid,nodev,mode=1777,size=6g)
# Only run an ARM interpreter in our rootless Podman user namespace.
if [[ $arch == arm64 ]]; then
  source scripts/build/local/arm64.sh
  start_emulator
fi
recipes=(scripts/build/local/prepare-image.sh scripts/ci/install-linux-deps.sh
         scripts/build/host-cuda.sh scripts/ci/ubuntu-apt.conf)
fingerprint=$( { echo "$base"; sha256sum "${recipes[@]}"; } | sha256sum | cut -c1-20)
image="localhost/plank1-$product:$fingerprint"
if ! pod image exists "$image"; then
  (
    context=$(mktemp -d "$store/recipes-XXXXXXXX")
    name=plank1-prepare-$product-$$
    trap 'pod rm -f "$name" >/dev/null 2>&1 || true; rm -rf -- "$context"' EXIT
    cp --parents "${recipes[@]}" "$context"
    pod run --name "$name" "${run[@]}" -v "$context:/recipes:ro" "$base" \
      bash /recipes/scripts/build/local/prepare-image.sh "$product"
    pod commit "$name" "$image"
  )
fi
if [[ $mode == prepare ]]; then echo "Ready: $image"; exit 0; fi
work="$store/work/$product"
mkdir -p "$work"/{cache,deps}
source_dir="$work/source"
mirror="$store/source"
# Keep the builder's Git database on local storage, including the 12 external pins.
(
  exec 9>"$store/source.lock"; flock 9
  if [[ ! -d $mirror/.git ]]; then
    git clone --no-checkout --no-recurse-submodules "$root" "$mirror"
  fi
  git -C "$mirror" fetch -q --no-tags --no-recurse-submodules "$root" "$sha"
  if [[ $product == linux-host ]]; then
    git -C "$mirror" checkout -q --detach "$sha"
    git -C "$mirror" submodule update --init --recursive --jobs 4 -- apps/host/linux
  fi
  # Package builds always start from a new Git checkout. Preserve the
  # fingerprinted Host dependency outside that tree during replacement.
  media=apps/host/linux/third-party/build-deps/build
  if [[ $mode != dev && -e $source_dir ]]; then
    if [[ $product == linux-host && -d $source_dir/$media ]]; then
      test ! -e "$work/cache/host-media"
      mv "$source_dir/$media" "$work/cache/host-media"
    fi
    # Source archives can contain subordinate UIDs. Remove only this
    # product's scratch checkout with the same user namespace as the build.
    pod unshare rm -rf -- "$source_dir"
  fi
  if [[ ! -d $source_dir/.git ]]; then
    git clone -q --local --no-checkout --no-recurse-submodules "$mirror" "$source_dir"
  fi
  git -C "$source_dir" fetch -q --no-tags --no-recurse-submodules "$mirror" "$sha"
  if [[ $mode == dev ]]; then
    # Build an ephemeral local revision. Do not touch the operator's index, refs or commits.
    index="$work/cache/edit-index"
    rm -f -- "$index"
    GIT_INDEX_FILE="$index" git -C "$source_dir" read-tree "$sha"
    git diff --no-ext-diff --no-textconv --binary "$sha" | GIT_INDEX_FILE="$index" git -C "$source_dir" apply --cached --allow-empty
    tree=$(GIT_INDEX_FILE="$index" git -C "$source_dir" write-tree)
    if [[ $tree != $(git -C "$source_dir" rev-parse "$sha^{tree}") ]]; then
      sha=$(git -C "$source_dir" -c user.name=PLANK -c user.email=build@example.org commit-tree "$tree" -p "$sha" -m 'Local development snapshot')
    fi
  fi
  git -C "$source_dir" checkout -q --detach "$sha"
  echo "$sha" >"$work/snapshot"
  if [[ $product == linux-host ]]; then
    bash scripts/build/init-product-submodules.sh "$mirror" "$source_dir" apps/host/linux
    if [[ -d $work/cache/host-media ]]; then
      mv "$work/cache/host-media" "$source_dir/$media"
    fi
  fi
)
test -z "$(git -C "$source_dir" status --porcelain)"
if [[ $mode != dev ]]; then test "$(<"$work/snapshot")" = "$sha"; fi
echo "Building $product $mode at $(git -C "$source_dir" rev-parse HEAD)"
log="$store/logs/$product-$mode.log"
if (( quick )); then log="$store/logs/$product-quick.log"; fi
pod unshare rm -rf -- "$work/packages" "$work/work"
mkdir "$work/packages" "$work/work"
runtime=("${run[@]}" --rm -v "$work:/plank" -w /plank/source -e PLANK_BUILD_BRANCH="$branch"
         -e PLANK_LOCAL_QUICK_CLIENT="$quick" -e PLANK_LOCAL_MODE="$mode"
         -e PLANK_TOOLCHAIN_ID="$fingerprint" -e PLANK_BUILD_JOBS="$jobs" -e DEBIAN_FRONTEND=noninteractive)
case $product in
  linux-*)
    pod run "${runtime[@]}" "$image" bash scripts/build/local/desktop.sh "$product" "$mode" 2>&1 | tee "$log"
    ;;
  relay-*)
    pod run "${runtime[@]}" "$image" bash scripts/build/local/relay.sh package "$arch" 2>&1 | tee "$log"
    pod run "${runtime[@]}" "$base" bash scripts/build/local/relay.sh install "$arch" 2>&1 | tee -a "$log"
    ;;
esac
if [[ $mode == verify ]]; then
  echo "Full local verification only. No catalog entry."
elif [[ $mode != dev ]]; then
  python3 scripts/build/local/collect.py "$work" "$root" "$branch" "$sha" "$quick"
fi
echo "$product $mode completed in ${SECONDS}s"
