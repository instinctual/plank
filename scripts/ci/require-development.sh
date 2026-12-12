#!/usr/bin/env bash
# Reduced test coverage is only available to an explicitly selected,
# unsigned hosted development build. Packaging never passes --development.
set -euo pipefail
[[ ${PLANK_CI_DEVELOPMENT:-false} == true && ${GITHUB_ACTIONS:-} == true &&
   ${RUNNER_ENVIRONMENT:-} == github-hosted && ${PLANK_CI_SIGNED:-false} == false &&
   ${GITHUB_REF_TYPE:-} == branch && ${GITHUB_REF:-} == "refs/heads/${GITHUB_REF_NAME:?}" &&
   ${PLANK_BUILD_BRANCH:?} != main && ${PLANK_MACOS_HOST_MIN_OS:-26.7} == 26.7 ]] || exit 2
case $GITHUB_REF_NAME in main|release|release-*|release/*|releases/*) exit 2 ;; esac
case "$GITHUB_EVENT_NAME:$GITHUB_REF_NAME" in
  push:dev-?*|workflow_dispatch:*) ;;
  *) exit 2 ;;
esac
