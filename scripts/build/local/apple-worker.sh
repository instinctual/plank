#!/bin/bash
# Run only through the private builder dispatch. No package or delivery mode.
set -euo pipefail
umask 077
product=$1; rev=$2; checksum=$3
[[ $(uname -s) == Darwin && $(uname -m) == arm64 && $rev =~ ^[0-9a-f]{40}$ ]] || exit 2
[[ -z ${GITHUB_ACTIONS:-} && -z ${RUNNER_ENVIRONMENT:-} && $EUID != 0 ]] || exit 2
case $product in host|client|vision|relay|ipad|pilot) ;; *) exit 2 ;; esac
source "$HOME/.config/plank-builder/paths.env"
cd "$PLANK_CANONICAL_ROOT"
if [[ $checksum != none ]]; then
  [[ $checksum =~ ^[0-9a-f]{64}$ ]] || exit 2
  bundle="$PLANK_DEP_ROOT/downloads/$checksum.bundle"
  trap 'rm -f "$bundle"' EXIT
  printf '%s  %s\n' "$checksum" "$bundle" | shasum -a 256 -c -
  git bundle verify "$bundle"
  git fetch --no-recurse-submodules --no-tags "$bundle" HEAD
  [[ $(git rev-parse FETCH_HEAD) == "$rev" ]]
  rm -f "$bundle"
  trap - EXIT
fi
git cat-file -e "$rev^{commit}"
export PLANK_BUILD_BRANCH=dev-local PLANK_CI_DEVELOPMENT=true PLANK_CI_SIGNED=false
export PLANK_WORK_ROOT="$PLANK_DEP_ROOT/work/local-$product"
export PLANK_SOURCE_ROOT="$PLANK_WORK_ROOT/source"
export PLANK_ARTIFACT_ROOT="$PLANK_WORK_ROOT/checks"
export GITHUB_STEP_SUMMARY="$PLANK_WORK_ROOT/summary.md"
unset PLANK_MACOS_DISTRIBUTION PLANK_MACOS_SIGNING_IDENTITY PLANK_MACOS_INSTALLER_IDENTITY
unset PLANK_MACOS_APP_PROVISION_PROFILE PLANK_NOTARY_PROFILE PLANK_QMAKE_COMPILER_CACHE
unset PLANK_AVP_CONFIGURE_ONLY PLANK_NATIVE_LIBRARY_HIT PLANK_LOCAL_CONTAINER
mkdir -p "$PLANK_WORK_ROOT"
mkdir "$PLANK_WORK_ROOT/active" || { echo 'Another build owns this product.' >&2; exit 1; }
trap 'rmdir "$PLANK_WORK_ROOT/active"' EXIT
if [[ ! -e "$PLANK_SOURCE_ROOT" ]]; then
  git worktree add -q --detach "$PLANK_SOURCE_ROOT" "$rev"
fi
cd "$PLANK_SOURCE_ROOT"
[[ -f .git && "$(git rev-parse --show-toplevel)" == "$PWD" ]]
changes=$(git status --porcelain)
[[ -z $changes ]] || { echo 'Local build worktree is dirty.' >&2; exit 1; }
git checkout -q --detach "$rev"
[[ $(git rev-parse HEAD) == "$rev" ]]
echo "Running $product development checks at $rev"
umask 022
export PYTHONDONTWRITEBYTECODE=1
case $product in
  host|client)
    export PLANK_LOCAL_APPLE=macos-$product
    bash scripts/ci/require-development.sh
    # The transport and qmake builds retain their own incremental outputs.
    # Standalone test directories and the Host assembly must start empty.
    for sub in host-build client-config-tests checks; do
      if [[ -e $PLANK_WORK_ROOT/$sub ]]; then
        [[ -d $PLANK_WORK_ROOT/$sub && ! -L $PLANK_WORK_ROOT/$sub ]]
        rm -rf -- "$PLANK_WORK_ROOT/$sub"
      fi
    done
    mkdir -p "$PLANK_ARTIFACT_ROOT"
    : >"$GITHUB_STEP_SUMMARY"
    bash scripts/ci/build.sh "$PLANK_LOCAL_APPLE"
    ;;
  relay)
    export PLANK_AVP_RELAY_BUILD_ROOT="$PLANK_WORK_ROOT/relay"
    export PLANK_AVP_RELAY_CONFIGURATION=Release PLANK_AVP_RELAY_BUILD_NUMBER=1
    bash apps/avp-relay/scripts/build-avp-relay.sh device
    ;;
  *)
    case $product in vision) target=device ;; ipad) target=ios-device ;; pilot) target=macos ;; esac
    python3 scripts/build/local/apple-native.py "$target"
    ;;
esac
[[ $(git rev-parse HEAD) == "$rev" ]]
changes=$(git status --porcelain)
[[ -z $changes ]]
echo "Verified $product at $rev in ${SECONDS}s (local development only)"
