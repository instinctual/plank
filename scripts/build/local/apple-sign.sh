#!/bin/bash
# One terminal authorization per exact desktop signing request. Never run via SSH.
set -euo pipefail
umask 077
[[ $# == 4 && -t 0 && -t 1 && -z ${SSH_CONNECTION:-} && -z ${GITHUB_ACTIONS:-} &&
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
job=$(pwd -P)
config="$HOME/.config/plank-builder"
private() {
  [[ -O $1 && ! -L $1 && $(stat -f %Lp "$1") == "$2" ]]
}
private "$config" 700
private "$config/paths.env" 600
source "$config/paths.env"
[[ ${job##*/} =~ ^sign\.[A-Za-z0-9]{8}$ && ${job%/*} == "$PLANK_DEP_ROOT/work" ]]
private "$job" 700
mkdir "$job/started"
state() {
  printf '%s\n' "$1" > "$job/state.new"
  mv "$job/state.new" "$job/state"
  printf 'PLANK signing job %s — %s\n' "${job##*/}" "$1"
}
finish() {
  local result=$?
  if [[ $result != 0 ]]; then state failed; fi
  if [[ ${used_sudo:-0} == 1 ]]; then /usr/bin/sudo -k; fi
}
trap finish EXIT
cd "$PLANK_CANONICAL_ROOT"
git show "$rev:scripts/build/local/apple-sign.sh" | cmp - "$job/worker.sh"
echo "Sign and submit to Apple for notarization: $product ($branch, macOS $target)"
echo "Source $rev"
echo 'Only approve a reviewed commit. No installer will run.'
if [[ $product == host || $product == both ]]; then
  echo 'The Host uses sudo for isolated installer and cross-user tests.'
fi
read -r -p 'Enter the first ten characters of the approved commit, or Return to cancel: ' confirmation
[[ $confirmation == "${rev:0:10}" ]] || exit 1
state preflight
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
  export PLANK_WORK_ROOT="$job/$role"
  mkdir "$PLANK_WORK_ROOT"
  if [[ $role == host ]]; then
    used_sudo=1
    /usr/bin/sudo -v
  fi
  echo 'Approve any expected Keychain prompts here. Build logs stay on this Mac.'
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
  if [[ $role == host ]]; then /usr/bin/sudo -k; used_sudo=0; fi
done
cd "$PLANK_CANONICAL_ROOT"
git worktree remove "$PLANK_SOURCE_ROOT"
state passed
