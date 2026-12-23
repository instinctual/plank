#!/usr/bin/env bash
# Run as container root only, with the build recipes mounted read-only.
set -euo pipefail
test -f /run/.containerenv && test "$(id -u)" = 0 || exit 2
cd /recipes
export DEBIAN_FRONTEND=noninteractive SYSTEMD_OFFLINE=1
case "${1:?product required}" in
  linux-host)
    dnf --disablerepo='*' \
      --repofrompath=ci-baseos,https://dl.rockylinux.org/vault/rocky/9.7/BaseOS/x86_64/os/ \
      --repofrompath=ci-appstream,https://dl.rockylinux.org/vault/rocky/9.7/AppStream/x86_64/os/ \
      --enablerepo=ci-baseos --enablerepo=ci-appstream \
      install -y git tar gzip python3 dnf-plugins-core
    bash scripts/ci/install-linux-deps.sh host
    dnf install -y --setopt=install_weak_deps=False \
      gcc-toolset-14-libasan-devel gcc-toolset-14-libubsan-devel
    dnf clean all
    ;;
  linux-client|relay-*)
    printf '#!/bin/sh\nexit 101\n' >/usr/sbin/policy-rc.d
    chmod 755 /usr/sbin/policy-rc.d
    for config in /etc/dpkg/dpkg.cfg.d/*; do
      test -f "$config" || continue
      sed -i '\|^path-exclude=/usr/share/doc/|d' "$config"
    done
    apt-get -o Acquire::Retries=3 update
    if [[ $1 == linux-client ]]; then
      apt-get install -y --no-install-recommends sudo ca-certificates
      bash scripts/ci/install-linux-deps.sh client
      apt-get install -c scripts/ci/ubuntu-apt.conf -y --no-install-recommends \
        gnome-shell dbus-x11 pipewire wireplumber libusb-1.0-0-dev python3-dbusmock \
        mesa-vulkan-drivers libvulkan-dev libgl1-mesa-dri \
        qml6-module-qtquick qml6-module-qtquick-window qml6-module-qtquick-controls \
        qml6-module-qtquick-layouts qml6-module-qtquick-templates qml6-module-qtqml-workerscript
    else
      apt-get install -y --no-install-recommends \
        build-essential cmake ninja-build pkg-config libudev-dev libavahi-client-dev \
        python3 python3-dbus python3-gi debhelper dh-python \
        curl ca-certificates git lintian bluez systemd wpasupplicant dbus iproute2
    fi
    apt-get clean
    ;;
  *) exit 2 ;;
esac
