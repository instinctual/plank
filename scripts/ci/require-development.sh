#!/usr/bin/env bash
# Reduced test coverage is only available to explicitly selected, unsigned development builds. Packaging never passes --development.
set -euo pipefail
if [[ -n ${PLANK_LOCAL_CONTAINER:-} ]]; then
  [[ -f /run/.containerenv && -z ${GITHUB_ACTIONS:-} &&
     ${PLANK_LOCAL_CONTAINER} =~ ^linux-(client|host)$ && ${PLANK_CI_DEVELOPMENT:-} == true &&
     ${PLANK_CI_SIGNED:-false} == false && ${PLANK_BUILD_BRANCH:-} == dev-local ]]
  exit
fi
[[ ${PLANK_CI_DEVELOPMENT:-false} == true && ${GITHUB_ACTIONS:-} == true &&
   ${RUNNER_ENVIRONMENT:-} == github-hosted && ${PLANK_CI_SIGNED:-false} == false &&
   ${GITHUB_REF_TYPE:-} == branch && ${GITHUB_REF:-} == "refs/heads/${GITHUB_REF_NAME:?}" &&
   ${PLANK_BUILD_BRANCH:?} != main && ${PLANK_MACOS_HOST_MIN_OS:-26.7} == 26.7 ]] || exit 2
case $GITHUB_REF_NAME in main|release|release-*|release/*|releases/*) exit 2 ;; esac
case "$GITHUB_EVENT_NAME:$GITHUB_REF_NAME" in
  push:dev-?*|workflow_dispatch:*) ;;
  *) exit 2 ;;
esac
