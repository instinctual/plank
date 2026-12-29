#!/usr/bin/env bash
# Dispatch a committed, trusted PLANK revision to a private development Mac.
# No GitHub credentials, signing material or untracked files cross this link.
set -euo pipefail
umask 077
# Parse the entire dispatch before opening a long-lived SSH connection.
# Replacing this file during a build cannot change the remaining commands.
dispatch() {
usage() {
  echo 'Usage: scripts/build/local-apple.sh {host|client|vision|relay|ipad|pilot}'
  echo '       scripts/build/local-apple.sh {host|client|vision|relay|ipad|pilot} --verify'
  echo '       scripts/build/local-apple.sh {vision|relay|ipad|pilot} --archive BUILD_NUMBER'
  echo '       scripts/build/local-apple.sh {vision|relay|ipad|pilot} --fetch-archive BUILD_NUMBER [SOURCE_SHA BRANCH]'
  echo '       scripts/build/local-apple.sh {host|client|both|fullscreen-probe} --sign [27.0]'
  echo '       scripts/build/local-apple.sh {host|client|both|fullscreen-probe} --collect RUN [27.0]'
}
mode=${2:-dev}
target=26.7
branch=dev-local
number=1
case ${1:-} in
  --help|-h) usage; exit 0 ;;
  host|client|both|fullscreen-probe|vision|relay|ipad|pilot) product=$1 ;;
  *) usage >&2; exit 2 ;;
esac
[[ -z ${GITHUB_ACTIONS:-} && -z ${RUNNER_ENVIRONMENT:-} ]] || exit 2
case $mode in
  dev) [[ $# == 1 && $product != both && $product != fullscreen-probe ]] || exit 2 ;;
  --verify) [[ $# == 2 && $product != both && $product != fullscreen-probe ]] || exit 2 ;;
  --archive|--fetch-archive)
    [[ ( $# == 3 || ( $# == 5 && $mode == --fetch-archive ) ) &&
       $product =~ ^(vision|relay|ipad|pilot)$ && $3 =~ ^[1-9][0-9]{0,3}\.[1-9][0-9]?$ ]] || exit 2
    number=$3 ;;
  --sign|--collect)
    [[ $product =~ ^(host|client|both|fullscreen-probe)$ ]] || exit 2
    count=2
    if [[ $mode == --collect ]]; then
      [[ ${3:-} =~ ^sign\.[A-Za-z0-9]{8}$ ]] || exit 2
      count=3
    fi
    if (( $# != count )); then
      [[ $# == $((count + 1)) && $product == host && ${!#} == 27.0 ]] || exit 2
      target=27.0
    fi ;;
  *) usage >&2; exit 2 ;;
esac
cd "$(dirname "$0")/../.."
if [[ $mode != --collect ]]; then
  changes=$(git status --porcelain --ignore-submodules=none)
  if [[ -n $changes ]]; then echo 'Commit local changes before sending a build.' >&2; exit 2; fi
  rev=$(git rev-parse --verify HEAD)
  [[ $rev =~ ^[0-9a-f]{40}$ ]] || exit 2
  [[ -z ${PLANK_CHECK_COMMIT:-} || $PLANK_CHECK_COMMIT == "$rev" ]] || exit 2
fi
if [[ $mode == --fetch-archive && $# == 5 ]]; then
  [[ $4 =~ ^[a-f0-9]{40}$ && $5 =~ ^[a-z0-9][a-z0-9-]{0,99}$ && $5 != local-verification ]] || exit 2
  rev=$4
  branch=$5
  git cat-file -e "$rev^{commit}"
elif [[ $mode == --sign || $mode == --archive || $mode == --fetch-archive ]]; then
  branch=$(git symbolic-ref --quiet --short HEAD) || exit 2
  [[ $branch =~ ^[a-z0-9][a-z0-9-]*$ && $branch != local-verification ]] || exit 2
  if [[ $branch == main && $mode != --fetch-archive ]]; then
    [[ $target == 26.7 && $(git ls-remote origin refs/heads/main | cut -f1) == "$rev" ]] || {
      echo 'Release packages require the current pushed main and standard target.' >&2; exit 2; }
  fi
fi
config="$HOME/.config/plank-builder/apple.ssh"
[[ -f $config && -O $config ]] || { echo 'Configure the private Apple builder SSH alias first.' >&2; exit 2; }
link=(ssh -T -F "$config" -o BatchMode=yes -o ForwardAgent=no -o StrictHostKeyChecking=yes
      -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=3 plank1-apple)
remote() { "${link[@]}" "$@"; }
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
if [[ $mode == --collect ]]; then
  read -r requested rev branch minimum < "artifacts/qualification/local-apple/$3.request"
  [[ $requested == "$product" && $minimum == "$target" ]] || exit 2
  python3 scripts/build/local/apple-collect.py "$product" "$rev" "$branch" "$target" "$3" "$guard" "${link[@]}"
  return
fi
if [[ $mode == --verify ]]; then
  branch=local-verification
  number=1.1
fi
base=$rev
if [[ $mode != --fetch-archive ]]; then
base=$({ echo "$guard"; cat <<'PREFLIGHT'
if git cat-file -e "$1^{commit}" 2>/dev/null; then echo "$1"; else git rev-parse HEAD; fi
PREFLIGHT
} | remote "/bin/bash -s -- $rev")
fi
[[ $base =~ ^[0-9a-f]{40}$ ]] || { echo 'Unexpected Mac checkout.' >&2; exit 1; }
transfer=$(mktemp -d)
trap 'rm -f "$transfer/source.bundle" "$transfer/worker"; rmdir "$transfer"' EXIT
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
if [[ $mode != --sign ]]; then
  if [[ $mode != --fetch-archive ]]; then
    git show "$rev:scripts/build/local/apple-worker.sh" > "$transfer/worker"
    remote "/bin/bash -s -- $product $rev $mode $branch $number" < "$transfer/worker"
  fi
  if [[ $mode != dev && $product =~ ^(vision|relay|ipad|pilot)$ ]]; then
    # Choose both paths from our request, never from downloaded metadata.
    filename=$(python3 -B - "$product" "$rev" "$branch" "$number" <<'PY'
import sys
sys.path.insert(0, 'scripts/build/local')
from apple_native_archive import Request
print(Request.from_git(*sys.argv[1:]).filename)
PY
)
    source=checks/$product
    if [[ $mode != --verify ]]; then source=exports/$rev-$branch-$number; fi
    trap 'rm -f -- "$transfer/source.bundle" "$transfer/worker" "$transfer/provenance.json" "$transfer/$filename"; rmdir "$transfer"' EXIT
    for file in provenance.json "$filename"; do
      remote "/bin/bash -s -- $product $source $file" <<MAC >"$transfer/$file"
$guard
cd "\$PLANK_DEP_ROOT/work/local-\$1"
[[ -f "\$2/\$3" && ! -L "\$2/\$3" && -O "\$2/\$3" ]]
cat "\$2/\$3"
MAC
    done
    output="artifacts/qualification/local-apple/$rev/$branch-$number"
    if [[ $mode == --verify ]]; then
      mkdir -p artifacts/qualification/local-apple
      output=$(mktemp -d "artifacts/qualification/local-apple/verify-$product.XXXXXXXX")
    fi
    python3 -B scripts/build/local/apple-native-collect.py "$product" --source "$transfer" \
      --commit "$rev" --branch "$branch" --build-number "$number" --output "$output"
  fi
else
  run=$({ echo "$guard"; cat <<'SIGN'
[[ $(stat -f %u /dev/console) == "$uid" ]]
work="$PLANK_DEP_ROOT/work"
[[ -O $work && -d $work && ! -L $work && $(stat -f %Lp "$work") == 700 ]]
allow="$HOME/.config/plank-builder/allow-local-signing"
[[ -f $allow && ! -L $allow && -O $allow && $(stat -f %Lp "$allow") == 600 &&
   $(< "$allow") == enabled ]] || { echo 'Local signing is disabled.' >&2; exit 2; }
job=$(mktemp -d "$work/sign.XXXXXXXX")
echo waiting > "$job/state"
git show "$2:scripts/build/local/apple-sign.sh" > "$job/worker.sh"
# The login keychain is available only in the build user's graphical session.
# Bootstrap once, without installing anything in a launchd search directory.
python3 - "$job" "$@" <<'PLIST'
import os, plistlib, pwd, subprocess, sys
from pathlib import Path
job = Path(sys.argv[1])
user = pwd.getpwuid(os.getuid()).pw_name
temp = subprocess.check_output(['/usr/bin/getconf', 'DARWIN_USER_TEMP_DIR'], text=True).strip()
environment = [f'HOME={Path.home()}', f'USER={user}', f'LOGNAME={user}', f'TMPDIR={temp}']
with (job / 'job.plist').open('xb') as output:
    plistlib.dump(dict(Label='la.instinctual.plank.' + job.name, RunAtLoad=True,
                        WorkingDirectory=str(job), LimitLoadToSessionType='Aqua',
                        ProgramArguments=['/usr/bin/env', '-i', *environment,
                                          'PATH=/usr/bin:/bin:/usr/sbin:/sbin',
                                          '/bin/bash', str(job / 'worker.sh'), *sys.argv[2:]],
                        StandardInPath='/dev/null', StandardOutPath=str(job / 'job.log'),
                        StandardErrorPath=str(job / 'job.log')), output)
PLIST
echo "${job##*/}"
SIGN
  } | remote "/bin/bash -s -- $product $rev $branch $target")
  [[ $run =~ ^sign\.[A-Za-z0-9]{8}$ ]] || exit 1
  mkdir -p artifacts/qualification/local-apple
  (set -C; echo "$product $rev $branch $target" > "artifacts/qualification/local-apple/$run.request")
  echo "Signing $product ($branch at $rev). Job $run"
  # A dropped connection after launch must still be recoverable by ID.
  { echo "$guard"; cat <<'LAUNCH'
job="$PLANK_DEP_ROOT/work/$1"
if [[ $(stat -f %u /dev/console) != "$uid" ]] ||
    ! /bin/launchctl bootstrap "gui/$uid" "$job/job.plist"; then
  if ! /bin/launchctl print "gui/$uid/la.instinctual.plank.$1" >/dev/null 2>&1 &&
      [[ $(< "$job/state") == waiting && ! -e $job/started ]]; then
    echo failed > "$job/state"
  fi
  exit 1
fi
LAUNCH
  } | remote "/bin/bash -s -- $run"
  python3 scripts/build/local/apple-collect.py "$product" "$rev" "$branch" "$target" "$run" "$guard" "${link[@]}"
fi
}
dispatch "$@"; exit "$?"
