#!/usr/bin/env bash
set -euo pipefail
role=${1:?product role required}
development=${PLANK_CI_DEVELOPMENT:-false}
if [[ -n ${PLANK_LOCAL_VERIFY:-} ]]; then
  [[ $PLANK_LOCAL_VERIFY == 1 && -z ${GITHUB_ACTIONS:-} && -z ${RUNNER_ENVIRONMENT:-} &&
     -z ${PLANK_LOCAL_SIGNING:-} && ${PLANK_LOCAL_APPLE:-} == "$role" &&
     $role =~ ^macos-(host|client)$ && $development == false &&
     ${PLANK_BUILD_BRANCH:-} == local-verification && $(uname -s) == Darwin && $EUID != 0 &&
     ${PLANK_MACOS_HOST_MIN_OS:-26.7} == 26.7 && ${PLANK_MAC_CLIENT_MIN_MACOS:-26.7} == 26.7 &&
     -z ${PLANK_MACOS_SIGNING_IDENTITY:-} && -z ${PLANK_MACOS_INSTALLER_IDENTITY:-} &&
     -z ${PLANK_MACOS_DISTRIBUTION:-} && -z ${PLANK_MACOS_APP_PROVISION_PROFILE:-} &&
     -z ${PLANK_NOTARY_PROFILE:-} && -z ${PLANK_NOTARY_KEYCHAIN:-} && -z ${PLANK_ASC_PRIVATE_KEY:-} ]] || exit 2
fi
if [[ -n ${PLANK_LOCAL_SIGNING:-} ]]; then
  [[ $PLANK_LOCAL_SIGNING == 1 && ! -t 0 && $development == false && $role =~ ^macos-(host|client)$ &&
     -z ${GITHUB_ACTIONS:-} && -z ${RUNNER_ENVIRONMENT:-} && -z ${SSH_CONNECTION:-} &&
     $(uname -s) == Darwin && $EUID != 0 && $(stat -f %u /dev/console) == "$EUID" ]] || exit 2
fi
# Reject requests from retired hosted signing entry points before running any tests.
[[ ${PLANK_CI_SIGNED:-false} == false ]] || exit 2
case $development in
  true)
    bash "$PLANK_SOURCE_ROOT/scripts/ci/require-development.sh"
    echo "### $role development build — focused checks only, no installer or release qualification" >> "$GITHUB_STEP_SUMMARY"
    ;;
  false) ;;
  *) exit 2 ;;
esac
export CARGO_HOME="$PLANK_CARGO_ROOT" RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export PATH="$CARGO_HOME/bin:$PATH"
export CARGO_NET_OFFLINE=true
# Standalone packagers cannot attest to the suites run by this driver.
export PLANK_PACKAGE_VALIDATION_LEVEL=full
python3 "$PLANK_SOURCE_ROOT/tests/network/test_datagram_sender.py"
case $role in
  linux-host)
    bash "$PLANK_SOURCE_ROOT/tests/protocol/test-occupancy-indicator.sh"
    export PLANK_HOST_FFMPEG_BUILD="$PLANK_SOURCE_ROOT/apps/host/linux/third-party/build-deps/build"
    export PLANK_HOST_FFMPEG_ROOT="$PLANK_DEP_ROOT/host-ffmpeg"
    export PLANK_BOOST_SOURCE_DIR="$PLANK_DEP_ROOT/boost-1.92.0"
    python3 "$PLANK_SOURCE_ROOT/tests/packaging/test-host-build-version.py"
    if [[ $development == true ]]; then
      bash "$PLANK_SOURCE_ROOT/scripts/build/build-host-package-binaries.sh" --development "$PLANK_WORK_ROOT/host-build"
    else
      # Add the sanitizer runtimes after sealing prepared media dependencies.
      if [[ ${PLANK_LOCAL_CONTAINER:-} == linux-host ]]; then
        rpm -q gcc-toolset-14-libasan-devel gcc-toolset-14-libubsan-devel
      else
        dnf install -y --setopt=install_weak_deps=False \
          gcc-toolset-14-libasan-devel gcc-toolset-14-libubsan-devel
      fi
      CC=/opt/rh/gcc-toolset-14/root/usr/bin/gcc CXX=/opt/rh/gcc-toolset-14/root/usr/bin/g++ PLANK_NATIVE10_SANITIZERS=1 \
        bash "$PLANK_SOURCE_ROOT/scripts/test/test-linux-native10.sh" "$PLANK_WORK_ROOT/native10-sanitizers"
      bash "$PLANK_SOURCE_ROOT/scripts/test/build-linux-native10-probes.sh" "$PLANK_ARTIFACT_ROOT/qualification/native10"
      mkdir -p "$PLANK_WORK_ROOT/tmp"
      bash "$PLANK_SOURCE_ROOT/scripts/ci/test-linux-host-input.sh" "$PLANK_WORK_ROOT/host-build"
      TMPDIR="$PLANK_WORK_ROOT/tmp" bash "$PLANK_SOURCE_ROOT/scripts/package/build-host-rpm.sh" "$PLANK_WORK_ROOT/host-build" "$PLANK_WORK_ROOT/host-package"
    fi
    ;;
  linux-client)
    # Application-only USB headers: install after sealing prepared media
    # dependencies so Tangent support does not invalidate the FFmpeg cache.
    if [[ ${PLANK_LOCAL_CONTAINER:-} != linux-client ]]; then
      sudo apt-get install -c scripts/ci/ubuntu-apt.conf -y --no-install-recommends libusb-1.0-0-dev
    fi
    pkg-config --exists libusb-1.0
    python3 "$PLANK_SOURCE_ROOT/tests/packaging/test-client-policy-upgrade.py"
    source "$PLANK_SOURCE_ROOT/scripts/package/client-package-identity.sh"
    plank_client_package_identity
    if [[ $development == true ]]; then
      bash "$PLANK_SOURCE_ROOT/scripts/build/build-client-package-binaries.sh" --development \
        "$PLANK_SOURCE_ROOT/apps/client" "$PLANK_DEP_ROOT/client-ffmpeg" "$PLANK_WORK_ROOT/client-build"
    else
      # Qualify and build the exact ordinary Client once, then package that binary.
      bash "$PLANK_SOURCE_ROOT/scripts/ci/test-qt-session.sh"
      if [[ ${PLANK_LOCAL_QUICK_CLIENT:-0} == 1 ]]; then
        PLANK_PACKAGE_VALIDATION_LEVEL=quick
      fi
      bash "$PLANK_SOURCE_ROOT/scripts/package/build-client-deb.sh" \
        "$PLANK_WORK_ROOT/client-build/app/$client_package" "$PLANK_DEP_ROOT/client-ffmpeg" \
        "$PLANK_WORK_ROOT/client-package" "$PLANK_SOURCE_ROOT/apps/client"
    fi
    ;;
  macos-host)
    source "$PLANK_SOURCE_ROOT/scripts/package/package-version.sh"
    plank_load_macos_host_package_version "$PLANK_SOURCE_ROOT"
    # Isolated installer filesystem fixture only; never install the product or
    # start its services on a builder. This also checks administrator log access.
    if [[ ${PLANK_LOCAL_SIGNING:-0} == 1 || ${PLANK_LOCAL_VERIFY:-0} == 1 ]]; then
      echo 'macos_root_filesystem_fixture=separate-unsigned-check'
    elif [[ $development == false ]]; then
      sudo -n /bin/bash "$PLANK_SOURCE_ROOT/tests/packaging/macos-pkg-scripts.sh" --filesystem
    fi
    PLANK_MACOS_SENDER_TIMING=1 bash "$PLANK_SOURCE_ROOT/scripts/build/build-macos-transport.sh" "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/transport"
    if [[ $development == true ]]; then
      PLANK_MACOS_HOST_VERSION="$PLANK_PACKAGE_VERSION" bash "$PLANK_SOURCE_ROOT/scripts/build/build-macos-host.sh" \
        --development "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/host-build" "$PLANK_WORK_ROOT/transport/release/libplank_transport.a"
    elif [[ ${PLANK_LOCAL_SIGNING:-0} == 1 ]]; then
      bash "$PLANK_SOURCE_ROOT/scripts/package/build-macos-host-pkg.sh" "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/host-package" "$PLANK_WORK_ROOT/transport/release/libplank_transport.a"
    else
      (
      # Prove app assembly does not inherit an operator's private umask.
      umask 077
      PLANK_MACOS_HOST_VERSION="$PLANK_PACKAGE_VERSION" bash "$PLANK_SOURCE_ROOT/scripts/build/build-macos-host.sh" \
        "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/host-build" "$PLANK_WORK_ROOT/transport/release/libplank_transport.a"
      )
    fi
    ;;
  macos-client)
    bash "$PLANK_SOURCE_ROOT/scripts/test/build-macos-configuration.sh" "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/client-config-tests"
    export PLANK_MAC_CLIENT_DEPS="$PLANK_DEP_ROOT/macos-client" PLANK_QT_ROOT="$PLANK_DEP_ROOT/qt/6.10.2/macos"
    if [[ $development == true ]]; then
      bash "$PLANK_SOURCE_ROOT/scripts/build/build-macos-client.sh" --development "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/client-build"
    elif [[ ${PLANK_LOCAL_SIGNING:-0} == 1 ]]; then
      bash "$PLANK_SOURCE_ROOT/scripts/package/build-macos-client-pkg.sh" "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/client-package"
    else
      bash "$PLANK_SOURCE_ROOT/scripts/build/build-macos-client.sh" "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/client-build"
    fi
    ;;
  *) exit 2 ;;
esac
test -z "$(git -C "$PLANK_SOURCE_ROOT" status --porcelain)"
if [[ $development == true ]]; then
  echo 'development_checks=pass installer=none full_qualification=not-performed'
elif [[ ${PLANK_LOCAL_SIGNING:-0} == 1 ]]; then
  echo 'local_package_gate=pass hardware_acceptance=not-performed'
elif [[ ${PLANK_LOCAL_VERIFY:-0} == 1 ]]; then
  echo 'local_unsigned_checks=pass privileged_checks=separate hardware_acceptance=not-performed'
elif [[ ${PLANK_LOCAL_QUICK_CLIENT:-0} == 1 ]]; then
  echo 'quick_package_gate=pass full_qualification=not-performed'
elif [[ -n ${PLANK_LOCAL_CONTAINER:-} ]]; then
  echo 'local_linux_checks=pass hardware_acceptance=not-performed'
else
  echo 'hosted_build_gate=pass hardware_acceptance=not-performed'
fi
if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
  echo "Build and qualification took ${SECONDS}s for $role." >> "$GITHUB_STEP_SUMMARY"
fi
