#!/usr/bin/env bash
# Dispatch the committed local revision, not an unverified remote branch tip.
set -euo pipefail
product=${1:-all}
clean_bootstrap=false
development=false
macos_host_min_os=26.7
diagnostic_ffmpeg_cache=
target_selected=false
for option in "${@:2}"; do
  case $option in
    --development)
      [[ $development == false ]] || exit 2
      development=true ;;
    --clean-bootstrap)
      [[ $clean_bootstrap == false ]] || exit 2
      clean_bootstrap=true ;;
    --macos-host-min-os=*)
      [[ $target_selected == false ]] || exit 2
      target_selected=true
      macos_host_min_os=${option#*=} ;;
    --diagnostic-ffmpeg-cache=*)
      [[ -z $diagnostic_ffmpeg_cache ]] || exit 2
      diagnostic_ffmpeg_cache=${option#*=} ;;
    *) echo 'Expected a build option after the product. Hosted Mac builds are unsigned.' >&2; exit 2 ;;
  esac
done
case $macos_host_min_os in 27.0|26.7) ;; *) exit 2;; esac
[[ $macos_host_min_os != 27.0 || $product == macos-host ]] || exit 2
case $product in all|linux-host|linux-native10-tests|linux-client|client-ui-preview|linux-client-vaapi-probe|macos-host|macos-client|macos-client-videotoolbox-probe|dependency-tests) ;; *) exit 2 ;; esac
[[ $product != linux-client-vaapi-probe || $clean_bootstrap == false ]] || exit 2
if [[ $product == linux-client-vaapi-probe ]]; then
  [[ $diagnostic_ffmpeg_cache =~ ^plank-linux-client-ffmpeg-v3-[0-9a-f]{64}$ ]] || exit 2
else
  [[ -z $diagnostic_ffmpeg_cache ]] || exit 2
fi
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$root"
changes=$(git status --porcelain)
[[ -z $changes ]] || { echo 'Commit the candidate before dispatch.' >&2; exit 1; }
branch=$(git symbolic-ref --quiet --short HEAD)
if [[ $development == true ]]; then
  case $product in linux-host|linux-client|macos-host|macos-client) ;; *) exit 2 ;; esac
  case $branch in main|release|release-*|release/*|releases/*) exit 2 ;; esac
  [[ $clean_bootstrap == false && $macos_host_min_os == 26.7 ]] || exit 2
fi
[[ $macos_host_min_os != 27.0 || $branch != main ]] || {
  echo 'Host 27.0 comparison builds require a candidate branch.' >&2; exit 2;
}
revision=$(git rev-parse HEAD)
remote=$(git ls-remote origin "refs/heads/$branch" | cut -f1)
test "$remote" = "$revision" || { echo 'Push this exact commit before dispatch.' >&2; exit 1; }
gh workflow run build.yml --ref "$branch" -f "product=$product" -f "source_sha=$revision" -f "development=$development" -f "clean_bootstrap=$clean_bootstrap" -f "macos_host_min_os=$macos_host_min_os" -f "diagnostic_ffmpeg_cache=$diagnostic_ffmpeg_cache"
