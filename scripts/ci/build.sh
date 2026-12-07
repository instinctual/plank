#!/usr/bin/env bash
set -euo pipefail
role=${1:?product role required}
export CARGO_HOME="$PLANK_CARGO_ROOT" RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export PATH="$CARGO_HOME/bin:$PATH"
export CARGO_NET_OFFLINE=true
python3 "$PLANK_SOURCE_ROOT/tests/network/test_datagram_sender.py"
case $role in
  linux-host)
    bash "$PLANK_SOURCE_ROOT/tests/protocol/test-occupancy-indicator.sh"
    export PLANK_HOST_FFMPEG_BUILD="$PLANK_SOURCE_ROOT/apps/host/linux/third-party/build-deps/build"
    export PLANK_HOST_FFMPEG_ROOT="$PLANK_DEP_ROOT/host-ffmpeg"
    export PLANK_BOOST_SOURCE_DIR="$PLANK_DEP_ROOT/boost-1.92.0"
    # Test-only runtimes, installed after dependency bootstrap/cache sealing:
    # neither FFmpeg nor Boost is built with sanitizer instrumentation.
    dnf install -y --setopt=install_weak_deps=False \
      gcc-toolset-14-libasan-devel gcc-toolset-14-libubsan-devel
    python3 "$PLANK_SOURCE_ROOT/tests/packaging/test-host-build-version.py"
    CC=/opt/rh/gcc-toolset-14/root/usr/bin/gcc CXX=/opt/rh/gcc-toolset-14/root/usr/bin/g++ PLANK_NATIVE10_SANITIZERS=1 \
      bash "$PLANK_SOURCE_ROOT/scripts/test/test-linux-native10.sh" "$PLANK_WORK_ROOT/native10-sanitizers"
    bash "$PLANK_SOURCE_ROOT/scripts/test/build-linux-native10-probes.sh" "$PLANK_ARTIFACT_ROOT/qualification/native10"
    mkdir -p "$PLANK_SOURCE_ROOT/apps/host/linux/cmake-build-ffmpeg-x264rgb-install" "$PLANK_WORK_ROOT/tmp"
    ln -s "$PLANK_HOST_FFMPEG_ROOT" "$PLANK_SOURCE_ROOT/apps/host/linux/cmake-build-ffmpeg-x264rgb-install/ffmpeg"
    bash "$PLANK_SOURCE_ROOT/scripts/ci/test-linux-host-input.sh" "$PLANK_WORK_ROOT/host-build"
    TMPDIR="$PLANK_WORK_ROOT/tmp" bash "$PLANK_SOURCE_ROOT/scripts/package/build-host-rpm.sh" "$PLANK_WORK_ROOT/host-build" "$PLANK_WORK_ROOT/host-package"
    ;;
  linux-client)
    # Application-only USB headers: install after sealing prepared media
    # dependencies so Tangent support does not invalidate the FFmpeg cache.
    sudo apt-get install -y --no-install-recommends libusb-1.0-0-dev
    python3 "$PLANK_SOURCE_ROOT/tests/packaging/test-client-policy-upgrade.py"
    source "$PLANK_SOURCE_ROOT/scripts/package/client-package-identity.sh"
    plank_client_package_identity
    # Qualify and build the exact ordinary Client once, then package that binary.
    bash "$PLANK_SOURCE_ROOT/scripts/ci/test-qt-session.sh"
    bash "$PLANK_SOURCE_ROOT/scripts/package/build-client-deb.sh" \
      "$PLANK_WORK_ROOT/client-build/app/$client_package" "$PLANK_DEP_ROOT/client-ffmpeg" \
      "$PLANK_WORK_ROOT/client-package" "$PLANK_SOURCE_ROOT/apps/client"
    ;;
  macos-host)
    source "$PLANK_SOURCE_ROOT/scripts/package/package-version.sh"
    plank_load_macos_host_package_version "$PLANK_SOURCE_ROOT"
    # Isolated installer filesystem fixture only; never install the product or
    # start its services on a builder. This also checks administrator log access.
    sudo -n /bin/bash "$PLANK_SOURCE_ROOT/tests/packaging/macos-pkg-scripts.sh" --filesystem
    PLANK_MACOS_SENDER_TIMING=1 bash "$PLANK_SOURCE_ROOT/scripts/build/build-macos-transport.sh" "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/transport"
    if [[ ${PLANK_CI_SIGNED:-false} = true ]]; then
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
    if [[ ${PLANK_CI_SIGNED:-false} = true ]]; then
      bash "$PLANK_SOURCE_ROOT/scripts/package/build-macos-client-pkg.sh" "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/client-package"
    else
      bash "$PLANK_SOURCE_ROOT/scripts/build/build-macos-client.sh" "$PLANK_SOURCE_ROOT" "$PLANK_WORK_ROOT/client-build"
    fi
    ;;
  *) exit 2 ;;
esac
test -z "$(git -C "$PLANK_SOURCE_ROOT" status --porcelain)"
echo 'hosted_build_gate=pass hardware_acceptance=not-performed'
