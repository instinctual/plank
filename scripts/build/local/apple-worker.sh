#!/bin/bash
# Trusted development and unsigned verification only.
set -euo pipefail
umask 077
product=$1; rev=$2; mode=${3:-dev}
[[ $mode == dev || $mode == --verify || $mode == --archive ]] || exit 2
[[ $(uname -s) == Darwin && $(uname -m) == arm64 && $rev =~ ^[0-9a-f]{40}$ ]] || exit 2
[[ -z ${GITHUB_ACTIONS:-} && -z ${RUNNER_ENVIRONMENT:-} && $EUID != 0 ]] || exit 2
case $product in host|client|vision|relay|ipad|pilot) ;; *) exit 2 ;; esac
config="$HOME/.config/plank-builder/paths.env"
[[ -O $config && -f $config && ! -L $config && $(stat -f %Lp "$config") == 600 ]] || exit 2
source "$config"
export PLANK_DEP_ROOT PLANK_CARGO_ROOT PLANK_RUSTUP_ROOT
cd "$PLANK_CANONICAL_ROOT"
git cat-file -e "$rev^{commit}"
export PLANK_BUILD_BRANCH=dev-local PLANK_CI_DEVELOPMENT=true PLANK_CI_SIGNED=false
if [[ $mode != dev ]]; then
  export PLANK_BUILD_BRANCH=local-verification PLANK_CI_DEVELOPMENT=false
  export PLANK_LOCAL_VERIFY=1 EXPECTED_SOURCE_SHA="$rev" PLANK_NATIVE_BUILD=1.1
  if [[ $mode == --archive ]]; then
    [[ $product =~ ^(vision|ipad|relay|pilot)$ && $4 =~ ^[a-z0-9][a-z0-9-]{0,99}$ &&
       $4 != local-verification && $5 =~ ^[1-9][0-9]{0,3}\.[1-9][0-9]?$ ]] || exit 2
    export PLANK_BUILD_BRANCH="$4" PLANK_NATIVE_BUILD="$5"
  fi
fi
export CARGO_HOME="${PLANK_CARGO_ROOT:?}" RUSTUP_HOME="${PLANK_RUSTUP_ROOT:?}"
export PATH="$CARGO_HOME/bin:$PATH" PLANK_BUILD_JOBS="${PLANK_BUILD_JOBS:-4}"
unset PYTHONOPTIMIZE
[[ $PLANK_DEP_ROOT == /* && $PLANK_DEP_ROOT != / && $PLANK_DEP_ROOT != "$PLANK_CANONICAL_ROOT" ]]
for directory in "$PLANK_DEP_ROOT" "$PLANK_DEP_ROOT/work" "$PLANK_DEP_ROOT/work/local-$product"; do
  if [[ ! -e $directory ]]; then
    mkdir -m 700 "$directory"
    if [[ $directory == "$PLANK_DEP_ROOT/work/local-$product" ]]; then
      : > "$directory/.plank-apple-work"
    fi
  fi
  [[ -d $directory && -O $directory && ! -L $directory && $(cd "$directory" && pwd -P) == "$directory" ]]
  [[ $(stat -f %Lp "$directory") == 700 ]]
done
export PLANK_WORK_ROOT="$PLANK_DEP_ROOT/work/local-$product"
[[ -f $PLANK_WORK_ROOT/.plank-apple-work && ! -L $PLANK_WORK_ROOT/.plank-apple-work &&
   -O $PLANK_WORK_ROOT/.plank-apple-work ]]
for item in summary.md checks host-build client-build client-config-tests transport relay native downloads; do
  [[ ! -L $PLANK_WORK_ROOT/$item ]] || exit 2
done
export PLANK_SOURCE_ROOT="$PLANK_WORK_ROOT/source"
export PLANK_ARTIFACT_ROOT="$PLANK_WORK_ROOT/checks"
export GITHUB_STEP_SUMMARY="$PLANK_WORK_ROOT/summary.md"
unset PLANK_MACOS_DISTRIBUTION PLANK_MACOS_SIGNING_IDENTITY PLANK_MACOS_INSTALLER_IDENTITY
unset PLANK_MACOS_APP_PROVISION_PROFILE PLANK_NOTARY_PROFILE PLANK_QMAKE_COMPILER_CACHE
unset PLANK_NOTARY_KEYCHAIN PLANK_ASC_PRIVATE_KEY PLANK_TESTFLIGHT_PRODUCT
unset PLANK_AVP_CONFIGURE_ONLY PLANK_NATIVE_LIBRARY_HIT PLANK_LOCAL_CONTAINER
active="$PLANK_DEP_ROOT/work/$product.active"
mkdir "$active" || { echo 'Another build owns this product.' >&2; exit 1; }
trap 'rmdir "$active"' EXIT
if [[ ! -e "$PLANK_SOURCE_ROOT" ]]; then
  git worktree add -q --detach "$PLANK_SOURCE_ROOT" "$rev"
fi
common=$(git rev-parse --path-format=absolute --git-common-dir)
git worktree list --porcelain | grep -Fx "worktree $PLANK_SOURCE_ROOT" >/dev/null
[[ -d $PLANK_SOURCE_ROOT && -O $PLANK_SOURCE_ROOT && ! -L $PLANK_SOURCE_ROOT ]]
cd "$PLANK_SOURCE_ROOT"
[[ -f .git && ! -L .git && "$(git rev-parse --show-toplevel)" == "$PWD" ]]
[[ $(git rev-parse --path-format=absolute --git-common-dir) == "$common" ]]
if git symbolic-ref -q HEAD >/dev/null; then echo 'Refusing to switch a local branch.' >&2; exit 1; fi
changes=$(git status --porcelain)
[[ -z $changes ]] || { echo 'Local build worktree is dirty.' >&2; exit 1; }
previous=$(git rev-parse --verify HEAD)
git checkout -q --detach "$rev"
[[ $(git rev-parse HEAD) == "$rev" ]]
echo "Running $product $mode checks at $rev"
umask 022
export PYTHONDONTWRITEBYTECODE=1
if [[ $mode != dev ]]; then
  # Keep the incremental development workspace intact. A full verification
  # always starts with empty outputs and has no signing or publication step.
  rm -rf -- "$PLANK_WORK_ROOT/checks"
  mkdir "$PLANK_WORK_ROOT/checks"
  case $product in
    host|client)
      [[ $(stat -f %u /dev/console) == "$(id -u)" ]] || exit 2
      export PLANK_WORK_ROOT="$PLANK_WORK_ROOT/checks" PLANK_LOCAL_APPLE="macos-$product"
      : >"$GITHUB_STEP_SUMMARY"
      bash scripts/ci/build.sh "macos-$product"
      ;;
    *)
      if [[ $mode == --archive ]]; then
        exports="$PLANK_WORK_ROOT/exports"
        [[ ! -L $exports ]]
        mkdir -p -m 700 "$exports"
        target="$exports/$rev-$PLANK_BUILD_BRANCH-$PLANK_NATIVE_BUILD"
        [[ ! -e $target && ! -L $target ]] || {
          echo 'Archive already built. Use --fetch-archive to resume collection.' >&2
          exit 2
        }
      fi
      python3 scripts/build/local/apple-native-check.py "$product"
      if [[ $mode == --archive ]]; then
        mv "$PLANK_ARTIFACT_ROOT/$product" "$target"
      fi ;;
  esac
  test -z "$(git status --porcelain)"
  echo "Verified $product at $rev in ${SECONDS}s (unsigned, local only)"
  exit
fi
case $product in
  host|client)
    export PLANK_LOCAL_APPLE=macos-$product
    bash scripts/ci/require-development.sh
    # Only a successful dev build can seed another one. qmake regenerates the
    # project recursively and Cargo rechecks the retained transport target.
    reuse=false
    stamp="$PLANK_WORK_ROOT/client-build/last-success"
    if [[ $product == client ]]; then
      export PLANK_MAC_CLIENT_DEPS="$PLANK_DEP_ROOT/macos-client" PLANK_QT_ROOT="$PLANK_DEP_ROOT/qt/6.10.2/macos"
      [[ ! -L $stamp ]] || exit 2
      fingerprint=$(python3 scripts/build/local/incremental.py --mac-client-fingerprint)
      if [[ -f $PLANK_WORK_ROOT/client-build/Makefile ]] &&
          python3 scripts/build/local/incremental.py macos-client "$stamp" "$fingerprint" "$previous"; then
        reuse=true
        echo 'Incremental Mac Client development build'
      fi
      rm -f "$stamp"
    fi
    for sub in host-build client-build client-config-tests checks; do
      if [[ $sub == client-build && $reuse == true ]]; then continue; fi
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
if [[ $product == client ]]; then
  printf '%s %s\n' "$rev" "$fingerprint" > "$stamp"
fi
echo "Verified $product at $rev in ${SECONDS}s (local development only)"
