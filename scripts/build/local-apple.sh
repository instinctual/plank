#!/usr/bin/env bash
# Dispatch a committed, trusted PLANK revision to a private development Mac.
# No GitHub credentials, signing material or untracked files cross this link.
set -euo pipefail
umask 077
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
base=$(remote "/bin/bash -s -- $rev" <<'PREFLIGHT'
set -euo pipefail
source "$HOME/.config/plank-builder/paths.env"
cd "$PLANK_CANONICAL_ROOT"
if git cat-file -e "$1^{commit}" 2>/dev/null; then echo "$1"; else git rev-parse HEAD; fi
PREFLIGHT
)
[[ $base =~ ^[0-9a-f]{40}$ ]] || { echo 'Unexpected Mac checkout.' >&2; exit 1; }
checksum=none
if [[ $rev != "$base" ]]; then
  transfer=$(mktemp -d)
  trap 'rm -f "$transfer/source.bundle"; rmdir "$transfer"' EXIT
  # Require the remote base to be in this history. An unexpected checkout
  # must never receive an automatic replacement or an unbounded history.
  git merge-base --is-ancestor "$base" "$rev"
  git bundle create "$transfer/source.bundle" HEAD "^$base"
  checksum=$(sha256sum "$transfer/source.bundle" | cut -d' ' -f1)
  [[ $checksum =~ ^[0-9a-f]{64}$ ]] || exit 2
  remote "/bin/bash -c 'set -euC; umask 077; source ~/.config/plank-builder/paths.env; cat > \"\$PLANK_DEP_ROOT/downloads/$checksum.bundle\"'" < "$transfer/source.bundle"
fi
remote "/bin/bash -s -- $product $rev $checksum" < scripts/build/local/apple-worker.sh
