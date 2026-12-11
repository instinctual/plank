#!/usr/bin/env bash
# Seed an unpublished candidate's external sources from a prepared public checkout.
set -euo pipefail

if [[ $# != 3 || ( $3 != apps/host/linux && $3 != apps/client ) ]]; then
  echo "Usage: $0 CANONICAL_ROOT CANDIDATE_ROOT {apps/host/linux|apps/client}" >&2
  exit 2
fi
canonical=$(realpath "$1")
candidate=$(realpath "$2")
product=$3
for root in "$canonical" "$candidate"; do
  [[ $(git -C "$root" rev-parse --show-toplevel) == "$root" ]]
done

seed() {
  local cache=$1 checkout=$2 prefix=$3 key path name pin
  local -a paths=() overrides=()
  [[ -f "$checkout/.gitmodules" ]] || return 0
  while read -r key path; do
    [[ -z $prefix || $path == "$prefix/"* ]] || continue
    name=${key#submodule.}
    name=${name%.path}
    pin=$(git -C "$checkout" rev-parse "HEAD:$path")
    if [[ ! -e "$cache/$path/.git" ]] ||
       ! git -C "$cache/$path" cat-file -e "${pin}^{commit}" 2>/dev/null; then
      echo "Missing retained dependency at $path ($pin)" >&2
      return 1
    fi
    overrides+=(-c "submodule.$name.url=$cache/$path")
    paths+=("$path")
  done < <(git -C "$checkout" config -f .gitmodules --get-regexp '^submodule\..*\.path$')
  if (( ${#paths[@]} )); then
    git -C "$checkout" submodule init -- "${paths[@]}"
    git -C "$checkout" -c protocol.file.allow=always "${overrides[@]}" \
      submodule update --checkout -- "${paths[@]}"
    git -C "$checkout" submodule sync -- "${paths[@]}"
    for path in "${paths[@]}"; do
      seed "$cache/$path" "$checkout/$path" ''
    done
  fi
}

seed "$canonical" "$candidate" "$product"
status=$(git -C "$candidate" submodule status --recursive -- "$product")
if [[ -z $status ]] || grep -Eq '^[+-U]' <<<"$status"; then
  echo "Candidate dependencies for $product do not match the index" >&2
  exit 1
fi
git -C "$candidate" diff --quiet HEAD -- "$product"
echo "Product dependencies match their recorded revisions."
