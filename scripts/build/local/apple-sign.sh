#!/bin/bash
# One-shot signing job in the dedicated build user’s GUI domain. No sudo or UI.
set -euo pipefail
umask 077
job=$(pwd -P)
[[ ${job##*/} =~ ^sign\.[A-Za-z0-9]{8}$ && -O $job && $(stat -f %Lp "$job") == 700 ]]
mkdir "$job/started"
state() {
  printf '%s\n' "$1" > "$job/state.new"
  mv "$job/state.new" "$job/state"
}
state preflight
on_error() {
  if [[ -n ${active:-} ]]; then rmdir "$active" || :; fi
  state failed
}
trap on_error EXIT
[[ $# == 4 && ! -t 0 && -z ${SSH_CONNECTION:-} && -z ${GITHUB_ACTIONS:-} &&
   -z ${RUNNER_ENVIRONMENT:-} && $EUID != 0 && $(uname -s) == Darwin &&
   $(uname -m) == arm64 && $(stat -f %u /dev/console) == "$EUID" ]] || exit 2
product=$1 rev=$2 branch=$3 target=$4
[[ $rev =~ ^[0-9a-f]{40}$ && $branch =~ ^[a-z0-9][a-z0-9-]*$ &&
   ( $target == 26.7 || ( $target == 27.0 && $product == host && $branch != main ) ) ]] || exit 2
case $product in
  host|client|fullscreen-probe) products=("$product") ;;
  both) products=(host client) ;;
  *) exit 2 ;;
esac
config="$HOME/.config/plank-builder"
private() {
  [[ -O $1 && ! -L $1 && $(stat -f %Lp "$1") == "$2" ]]
}
private "$config" 700
private "$config/paths.env" 600
source "$config/paths.env"
[[ ${job%/*} == "$PLANK_DEP_ROOT/work" ]]
cd "$PLANK_CANONICAL_ROOT"
git show "$rev:scripts/build/local/apple-sign.sh" | cmp - "$job/worker.sh"
private "$config/allow-local-signing" 600
[[ $(< "$config/allow-local-signing") == enabled ]]
private "$config/signing.env" 600
source "$config/signing.env"
export PLANK_BUILD_BRANCH=$branch PLANK_MACOS_HOST_MIN_OS=$target PLANK_MAC_CLIENT_MIN_MACOS=26.7
export PLANK_CI_DEVELOPMENT=false PLANK_LOCAL_SIGNING=1 PYTHONDONTWRITEBYTECODE=1
export PLANK_SOURCE_ROOT="$job/source" PLANK_ARTIFACT_ROOT="$job/packages"
export PLANK_DEP_ROOT PLANK_CARGO_ROOT PLANK_RUSTUP_ROOT
export PLANK_BUILD_JOBS="${PLANK_BUILD_JOBS:-4}"
unset PLANK_MAC_CLIENT_BUILD PLANK_QMAKE_COMPILER_CACHE PYTHONOPTIMIZE
: "${PLANK_NOTARY_PROFILE:?}" "${PLANK_NOTARY_KEYCHAIN:?}"
[[ $PLANK_MACOS_TEAM_ID =~ ^[A-Z0-9]{10}$ ]]
identities=$(security find-identity -v)
for kind in Application Installer; do
  if [[ $product == fullscreen-probe && $kind == Installer ]]; then continue; fi
  identity=$PLANK_MACOS_SIGNING_IDENTITY
  if [[ $kind == Installer ]]; then identity=$PLANK_MACOS_INSTALLER_IDENTITY; fi
  [[ $identity =~ ^[[:xdigit:]]{40}$ ]]
  grep -F "$identity \"Developer ID $kind:" <<< "$identities" | grep -F "($PLANK_MACOS_TEAM_ID)\"" >/dev/null
done
unset identities
xcrun notarytool history --keychain-profile "$PLANK_NOTARY_PROFILE" --keychain "$PLANK_NOTARY_KEYCHAIN" \
    --output-format json >/dev/null 2>"$job/preflight.log"
mkdir "$PLANK_ARTIFACT_ROOT"
umask 022
git worktree add -q --detach "$PLANK_SOURCE_ROOT" "$rev"
cd "$PLANK_SOURCE_ROOT"
clean_source() {
  [[ $(git rev-parse HEAD) == "$rev" ]] && git status --porcelain --ignore-submodules=none > "$job/changes" &&
    [[ ! -s "$job/changes" ]]
}
clean_source
for role in "${products[@]}"; do
  state "$role"
  # Serialize with the development worker. In particular, Host transport
  # qualification uses two fixed loopback ports.
  mkdir "$PLANK_DEP_ROOT/work/$role.active"
  active="$PLANK_DEP_ROOT/work/$role.active"
  export PLANK_WORK_ROOT="$job/$role"
  mkdir "$PLANK_WORK_ROOT"
  (umask 077; : > "$job/$role.log")
  if [[ $role == fullscreen-probe ]]; then
    for step in --build --package; do
      bash scripts/package/build-macos-fullscreen-probe.sh "$step" "$PLANK_SOURCE_ROOT" \
          "$PLANK_WORK_ROOT/probe" >>"$job/$role.log" 2>&1
    done
  else
    bash scripts/ci/build.sh "macos-$role" >>"$job/$role.log" 2>&1
  fi
  clean_source
  # Each product has already verified and copied its stapled file into
  # packages/. Keep the receipt and logs, discard only this job's scratch.
  case $role in
    host) receipt=host-package/host-notary.json ;;
    client) receipt=client-package/pkg-notary.json ;;
    fullscreen-probe) receipt=probe/notary.json ;;
  esac
  /usr/bin/install -m 600 "$job/$role/$receipt" "$job/$role-notary.json"
  rm -rf -- "$job/$role"
  rmdir "$active"
  unset active
done
cd "$PLANK_CANONICAL_ROOT"
git worktree remove "$PLANK_SOURCE_ROOT"
trap - EXIT
state passed
