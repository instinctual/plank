#!/usr/bin/env bash
# Dispatch a committed, trusted PLANK revision to a private development Mac.
# No GitHub credentials, signing material or untracked files cross this link.
set -euo pipefail
umask 077
# Parse the entire dispatch before opening a long-lived SSH connection.
# Replacing this file during a build cannot change the remaining commands.
dispatch() {
usage() { echo 'Usage: scripts/build/local-apple.sh {host|client|vision|relay|ipad|pilot}'; }
case ${1:-} in
  --help|-h) usage; exit 0 ;;
  host|client|vision|relay|ipad|pilot) product=$1 ;;
  *) usage >&2; exit 2 ;;
esac
[[ $# == 1 && -z ${GITHUB_ACTIONS:-} && -z ${RUNNER_ENVIRONMENT:-} ]] || exit 2
cd "$(dirname "$0")/../.."
changes=$(git status --porcelain --ignore-submodules=none)
if [[ -n $changes ]]; then echo 'Commit local changes before sending a build.' >&2; exit 2; fi
rev=$(git rev-parse --verify HEAD)
[[ $rev =~ ^[0-9a-f]{40}$ ]] || exit 2
config="$HOME/.config/plank-builder/apple.ssh"
[[ -f $config && -O $config ]] || { echo 'Configure the private Apple builder SSH alias first.' >&2; exit 2; }
remote() { ssh -T -F "$config" -o BatchMode=yes -o ForwardAgent=no -o StrictHostKeyChecking=yes plank1-apple "$@"; }
guard=$(cat <<'GUARD'
set -euo pipefail
umask 077
uid=$(id -u)
[[ $(uname -s) == Darwin && $(uname -m) == arm64 && $uid =~ ^[1-9][0-9]*$ &&
   -z ${GITHUB_ACTIONS:-} && -z ${RUNNER_ENVIRONMENT:-} ]] || exit 2
config="$HOME/.config/plank-builder/paths.env"
[[ -O $config && -f $config && ! -L $config && $(stat -f %Lp "$config") == 600 ]] || exit 2
source "$config"
for path in "$PLANK_CANONICAL_ROOT" "$PLANK_DEP_ROOT" "$PLANK_DEP_ROOT/downloads"; do
  [[ $path == /* && $path != / && -O $path && -d $path && ! -L $path &&
     $(cd "$path" && pwd -P) == "$path" && $(stat -f %Lp "$path") == 700 ]] || exit 2
done
cd "$PLANK_CANONICAL_ROOT"
[[ $(git rev-parse --show-toplevel) == "$PWD" ]] || exit 2
GUARD
)
base=$({ echo "$guard"; cat <<'PREFLIGHT'
if git cat-file -e "$1^{commit}" 2>/dev/null; then echo "$1"; else git rev-parse HEAD; fi
PREFLIGHT
} | remote "/bin/bash -s -- $rev")
[[ $base =~ ^[0-9a-f]{40}$ ]] || { echo 'Unexpected Mac checkout.' >&2; exit 1; }
transfer=$(mktemp -d)
trap 'rm -f "$transfer/source.bundle" "$transfer/worker"; rmdir "$transfer"' EXIT
git show "$rev:scripts/build/local/apple-worker.sh" > "$transfer/worker"
if [[ $rev != "$base" ]]; then
  git merge-base --is-ancestor "$base" "$rev"
  git bundle create "$transfer/source.bundle" HEAD "^$base"
  [[ $(git bundle list-heads "$transfer/source.bundle" HEAD) == "$rev HEAD" ]] || exit 1
  checksum=$(sha256sum "$transfer/source.bundle" | cut -d' ' -f1)
  [[ $checksum =~ ^[0-9a-f]{64}$ ]] || exit 2
  # Transfer to a fresh directory. Even an interrupted upload is isolated
  # from another product starting from the same SHA.
  receiver=$(cat <<'RECEIVE'
stage=$(mktemp -d "$PLANK_DEP_ROOT/downloads/inbox.XXXXXXXX")
cleanup() { rm -f "$stage/source.bundle"; rmdir "$stage"; }
trap cleanup EXIT
bundle=$stage/source.bundle
cat >"$bundle"
echo "$2  $bundle" | shasum -a 256 -c -
git bundle verify "$bundle"
[[ $(git bundle list-heads "$bundle" HEAD) == "$1 HEAD" ]]
git fetch --no-write-fetch-head --no-tags --no-recurse-submodules "$bundle" HEAD
git cat-file -e "$1^{commit}"
RECEIVE
  )
  remote "/bin/bash -c '$guard
$receiver' -- $rev $checksum" < "$transfer/source.bundle"
fi
remote "/bin/bash -s -- $product $rev" < "$transfer/worker"
}
dispatch "$@"; exit "$?"
