#!/usr/bin/env bash
# CMake copies the FFmpeg working tree, including a gitfile that locates the
# upstream object database. Resolve that pin again after restoring the cache.
set -euo pipefail
if [[ $# != 2 ]]; then
  echo "Usage: $0 PLANK_SOURCE_ROOT PREPARED_BUILD_DIR" >&2
  exit 2
fi
root=$(realpath -e -- "$1")
prepared=$(realpath -e -- "$2/FFmpeg/FFmpeg")
relative=apps/host/linux/third-party/build-deps/third-party/FFmpeg/FFmpeg
upstream="$root/$relative"
[[ -e "$upstream/.git" && "$prepared" != "$(realpath -e -- "$upstream")" ]]
expected=$(git -C "$root" rev-parse "HEAD:$relative")
[[ $(git -C "$upstream" rev-parse HEAD) == "$expected" ]] || {
  echo 'Upstream FFmpeg checkout differs from the PLANK source pin' >&2
  exit 1
}
[[ -f "$prepared/.git" && ! -L "$prepared/.git" ]] || {
  echo 'Prepared FFmpeg is missing its copied Git directory pointer' >&2
  exit 1
}
database=$(git -C "$upstream" rev-parse --absolute-git-dir)
pointer="gitdir: $(realpath --relative-to="$prepared" -- "$database")"
if [[ $(<"$prepared/.git") != "$pointer" ]]; then
  temporary=$(mktemp "$prepared/.git.plank.XXXXXXXX")
  trap 'rm -f -- "$temporary"' EXIT
  printf '%s\n' "$pointer" > "$temporary"
  mv -fT -- "$temporary" "$prepared/.git"
fi
