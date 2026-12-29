#!/usr/bin/env bash
# Trusted Builder only. Test a clean local revision without building a package.
set -euo pipefail
umask 077
case ${1:-} in
  clipboard) product=linux-host ;;
  transport|vulkan) product=linux-client ;;
  *) echo 'Usage: bash scripts/build/local/extra-linux.sh {clipboard|transport|vulkan}' >&2; exit 2 ;;
esac
[[ $# == 1 && $EUID != 0 && -z ${GITHUB_ACTIONS:-} ]] || exit 2
suite=$1
root=$(cd "$(dirname "$0")/../../.." && pwd -P)
cd "$root"
if [[ -f $HOME/.config/plank-builder/paths.env ]]; then
  source "$HOME/.config/plank-builder/paths.env"
fi
store=$(realpath -e "${PLANK_LOCAL_ROOT:?Set PLANK_LOCAL_ROOT on the dedicated Builder}")
[[ $store != / && -O $store && $store != "$root" && $store != *[[:space:]:]* &&
   -f $store/.plank1-builder && -O $store/.plank1-builder &&
   ! -L $store/work && ! -L $store/cache && ! -L $store/logs ]] || exit 2
case $(stat -f -c %T "$store") in xfs|ext2/ext3|btrfs) ;; *) echo 'Local build storage required.' >&2; exit 2 ;; esac
[[ -z $(git status --porcelain --ignore-submodules=none) ]] || {
  echo 'Commit changes before running standalone Linux checks.' >&2; exit 2;
}
sha=$(git rev-parse --verify HEAD)
[[ -z ${PLANK_CHECK_COMMIT:-} || $PLANK_CHECK_COMMIT == "$sha" ]] || exit 2
exec 8>"$store/extra-$suite.lock"
flock -n 8 || { echo "$suite checks are already running." >&2; exit 1; }
source scripts/build/local/extra-linux-image.sh
pod image exists "$image" || {
  echo "Missing prepared image. Run scripts/build/local-linux.sh ${product#linux-} prepare." >&2; exit 1;
}
mkdir -p "$store"/{logs,work}
scratch=$(mktemp -d "$store/work/extra-$suite-XXXXXXXX")
trap 'pod unshare rm -rf -- "$scratch"' EXIT

# Fetch only local objects. The X11 fixture also needs a historical source
# revision. Keep both commits independent of the product mirror and worktrees.
snapshot="$scratch/source"
git init --quiet "$snapshot"
revisions=("$sha")
if [[ $suite == clipboard ]]; then
  baseline=$(sed -nE 's/^[[:space:]]*baseline=([0-9a-f]{40})$/\1/p' apps/host/linux/tests/clipboard/run-x11-backend.sh)
  [[ $baseline =~ ^[0-9a-f]{40}$ ]] || exit 1
  revisions+=("$baseline")
fi
git -C "$snapshot" fetch -q --no-tags --no-recurse-submodules --depth=1 "$root" "${revisions[@]}"
git -C "$snapshot" checkout -q --detach "$sha"
test "$(git -C "$snapshot" rev-parse HEAD)" = "$sha"

# Materialize only the three pinned Git links. The Loader test adds a temporary
# worktree, so these must have independent Git databases inside the snapshot.
seed_vulkan_source() {
  local path="apps/host/linux/third-party/$1" pin seed
  pin=$(git -C "$snapshot" rev-parse "HEAD:$path")
  for seed in "$root/$path" "$store/source/$path"; do
    if [[ -e "$seed/.git" ]] && git -C "$seed" cat-file -e "${pin}^{commit}" 2>/dev/null; then
      git init --quiet "$snapshot/$path"
      git -C "$snapshot/$path" fetch -q --no-tags --no-recurse-submodules --depth=1 "$seed" "$pin"
      git -C "$snapshot/$path" checkout -q --detach "$pin"
      test "$(git -C "$snapshot/$path" rev-parse HEAD)" = "$pin"
      echo "$path at $pin"
      return 0
    fi
  done
  echo "Missing local dependency $path at $pin" >&2
  return 1
}

runtime=("${run[@]}" --rm --pull=never -v "$snapshot:/plank/source" -w /plank/source)
worker=scripts/build/local/extra-linux-worker.sh
run_suite() {
  echo "Running isolated $suite checks at $sha"
  if [[ $suite == vulkan ]]; then
    seed_vulkan_source googletest
    seed_vulkan_source build-deps/third-party/FFmpeg/Vulkan-Headers
    seed_vulkan_source build-deps/third-party/FFmpeg/Vulkan-Loader
    pod run "${runtime[@]}" --network=none "$image" timeout 30m bash "$worker" vulkan
  elif [[ $suite == clipboard ]]; then
    # Add Xvfb to a separate image once, without mounting any project data.
    xvfb="localhost/plank1-extra-clipboard:$fingerprint"
    if ! pod image exists "$xvfb"; then
      (
        name="plank1-xvfb-$$"
        trap 'pod rm -f "$name" >/dev/null || true' EXIT
        pod run --name "$name" --pull=never "${run[@]}" "$image" bash -ec '
          dnf --disablerepo="*" --enablerepo=baseos,appstream,crb \
            install -y --setopt=install_weak_deps=False xorg-x11-server-Xvfb
          dnf clean all
          command -v Xvfb'
        pod commit "$name" "$xvfb"
      )
    fi
    pod run "${runtime[@]}" --network=none "$xvfb" timeout 15m bash "$worker" clipboard
  else
    # Only the pinned compiler is mounted from the Client, read-only. Keep
    # test-only dependencies and compiler objects out of both product caches.
    source scripts/build/rust-toolchain.sh
    channel=$(plank_rust_channel "$root")
    deps="$store/work/linux-client/deps"
    toolchain="$deps/rustup/toolchains/$channel-x86_64-unknown-linux-gnu"
    [[ -x $toolchain/bin/cargo && -x $toolchain/bin/rustc ]] || {
      echo 'Prepare the pinned toolchain with a Client development build first.' >&2; exit 1;
    }
    cache="$store/cache/extra-transport"
    [[ ! -L $cache && ${PLANK_BUILD_JOBS:-8} =~ ^[1-9][0-9]*$ ]] || exit 2
    mkdir -p "$cache"/{cargo,telegraf,objects}
    for part in registry/index registry/cache git/db; do
      if [[ ! -e $cache/cargo/$part && -d $deps/cargo/$part ]]; then
        mkdir -p "$cache/cargo/${part%/*}"
        cp -a --reflink=auto "$deps/cargo/$part" "$cache/cargo/$part"
      fi
    done
    mkdir -p "$snapshot/build/metrics-telegraf/telegraf"
    runtime+=(-v "$toolchain:/toolchain:ro" -v "$cache/cargo:/plank/cargo"
              -v "$cache/telegraf:/plank/source/build/metrics-telegraf/telegraf"
              -e CARGO_BUILD_JOBS="${PLANK_BUILD_JOBS:-8}")
    pod run "${runtime[@]}" "$image" timeout 10m bash "$worker" prepare-transport
    pod run "${runtime[@]}" -v "$cache/objects:/plank/objects" --network=none "$image" \
      timeout 30m bash "$worker" transport
  fi
  test -z "$(git -C "$snapshot" status --porcelain)"
  echo "$suite checks passed at $sha in ${SECONDS}s"
}
run_suite 2>&1 | tee "$store/logs/extra-$suite.log"
