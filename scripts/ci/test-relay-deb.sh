#!/usr/bin/env bash
# This script installs and removes the built DEB. Only use a disposable container.
set -euo pipefail
[[ -f /run/.containerenv || -f /.dockerenv ]] || exit 2
test -x /usr/sbin/policy-rc.d
repo=$(cd "$(dirname "$0")/../.." && pwd)
cd "$repo/apps/avp-relay"
architecture=${2:?architecture required}
test "$(dpkg --print-architecture)" = "$architecture"
source /etc/os-release
platform=$ID-$VERSION_ID
case "$platform/$architecture" in ubuntu-26.04/amd64|debian-13/arm64) ;; *) exit 2 ;; esac
case $1 in
  package)
    mkdir -p artifacts/logs
    package_version=$(<"$repo/packaging/VERSION")
    package=(artifacts/deb/"$package_version"/$platform/$architecture/plank-avp-relay_*.deb)
    test "${#package[@]}" = 1
    test "$(dpkg-deb -f "${package[0]}" Version)" = "$package_version"
    test "$(dpkg-deb -f "${package[0]}" Architecture)" = "$architecture"
    dependencies=$(dpkg-deb -f "${package[0]}" Depends)
    # ctypes does not require the builder's CPython minor version.
    [[ ! $dependencies =~ python3\.[0-9] ]]
    lintian --fail-on error,warning "${package[0]}" 2>&1 | tee artifacts/logs/lintian.log
    apt-get install -y "./${package[0]}"
    plank-avp-relay --check-config
    python3 tests/installed_relay_smoke.py /
    dpkg --verify plank-avp-relay
    readelf -h /usr/lib/plank-avp-relay/libplank_avp_relay.so | tee artifacts/logs/elf-header.log
    systemd-analyze verify /lib/systemd/system/plank-avp-relay.service /lib/systemd/system/plank-avp-relay-hardware.service
    systemd-analyze verify /lib/systemd/system/plank-tablet-relay.service
    systemd-analyze verify /lib/systemd/system/plank-avp-relay-usb.service
    /usr/lib/plank-avp-relay/plank-avp-relay-usb --check-config
    systemd-analyze verify /lib/systemd/system/plank-avp-relay-wifi.service
    /usr/lib/plank-avp-relay/plank-avp-relay-wifi --check-config
    dpkg-query -W -f='${Status}\n' wpasupplicant rfkill | grep -c 'install ok installed' | grep -qx 2
    test -x /usr/libexec/bluetooth/bluetoothd
    test -x /usr/sbin/avahi-daemon
    dpkg-query -W -f='${Status}\n' avahi-daemon | grep -q 'install ok installed'
    systemd-analyze verify /lib/systemd/system/avahi-daemon.service
    systemd-analyze verify /lib/systemd/system/bluetooth.service
    cd "$(dirname "${package[0]}")"
    sha256sum -c SHA256SUMS
    ;;
  install)
    package=(artifacts/deb/*/$platform/$architecture/plank-avp-relay_*.deb)
    test "${#package[@]}" = 1
    package_version=$(dpkg-deb -f "${package[0]}" Version)
    test "$package_version" = "$(<"$repo/packaging/VERSION")"
    test "$(dirname "${package[0]}")" = "artifacts/deb/$package_version/$platform/$architecture"
    (cd "$(dirname "${package[0]}")" && sha256sum -c SHA256SUMS)
    apt-get install -y "./${package[0]}"
    plank-avp-relay --check-config
    python3 tests/installed_relay_smoke.py /
    dpkg --verify plank-avp-relay
    systemd-analyze verify /lib/systemd/system/plank-avp-relay.service /lib/systemd/system/plank-avp-relay-hardware.service
    systemd-analyze verify /lib/systemd/system/plank-tablet-relay.service
    systemd-analyze verify /lib/systemd/system/plank-avp-relay-usb.service
    /usr/lib/plank-avp-relay/plank-avp-relay-usb --check-config
    systemd-analyze verify /lib/systemd/system/plank-avp-relay-wifi.service
    /usr/lib/plank-avp-relay/plank-avp-relay-wifi --check-config
    dpkg-query -W -f='${Status}\n' wpasupplicant rfkill | grep -c 'install ok installed' | grep -qx 2
    test -L /lib/firmware/updates/rtl_bt/rtl8851bu_fw.bin
    test -x /usr/sbin/avahi-daemon
    dpkg-query -W -f='${Status}\n' avahi-daemon | grep -q 'install ok installed'
    /usr/lib/plank-avp-relay/plank-avp-relay-hardware --firmware-only
    # Exercise the actual postinst's Armbian-only branch without a board.
    test ! -e /etc/armbian-release
    printf 'GOVERNOR="performance"\nENABLED="false"\nMAX_SPEED=2016000\n' > /etc/default/cpufrequtils
    cp /etc/default/cpufrequtils /tmp/cpufrequtils-before
    # Upgrade an earlier customized conffile: remove only its retired
    # Router subnet option before starting the strict USB helper.
    printf '\nrouter_address = 10.55.0.1/24\n' >> /etc/plank-avp-relay/usb-network.conf
    apt-get install --reinstall -y "./${package[0]}"
    ! grep -q '^router_address' /etc/plank-avp-relay/usb-network.conf
    grep -qx 'router_address = 10.55.0.1/24' /var/backups/plank-avp-relay/usb-network.before-fixed-subnet
    /usr/lib/plank-avp-relay/plank-avp-relay-usb --check-config
    cmp /etc/default/cpufrequtils /tmp/cpufrequtils-before
    touch /etc/armbian-release
    # Reinstall and removal must retain private Wi-Fi enrollment. No
    # hardware is claimed in this container, so removal stays inert.
    install -d -m 0700 /var/lib/plank-avp-relay/wifi
    printf 'private fixture\n' > /var/lib/plank-avp-relay/wifi/wpa.conf
    chmod 600 /var/lib/plank-avp-relay/wifi/wpa.conf
    cp /var/lib/plank-avp-relay/wifi/wpa.conf /tmp/wifi-before
    install -d -m 0700 -o plank-relay -g plank-relay /var/lib/plank-tablet-relay
    printf 'private retention fixture\n' > /var/lib/plank-tablet-relay/package-retention-fixture
    chown plank-relay:plank-relay /var/lib/plank-tablet-relay/package-retention-fixture
    chmod 600 /var/lib/plank-tablet-relay/package-retention-fixture
    cp /var/lib/plank-tablet-relay/package-retention-fixture /tmp/raw-state-before
    apt-get install --reinstall -y "./${package[0]}"
    cmp /var/lib/plank-avp-relay/wifi/wpa.conf /tmp/wifi-before
    cmp /var/lib/plank-tablet-relay/package-retention-fixture /tmp/raw-state-before
    grep -qx 'GOVERNOR="schedutil"' /etc/default/cpufrequtils
    grep -qx 'ENABLED="true"' /etc/default/cpufrequtils
    grep -qx 'MAX_SPEED=2016000' /etc/default/cpufrequtils
    cmp /var/backups/plank-avp-relay/cpufrequtils.before-schedutil /tmp/cpufrequtils-before
    apt-get remove -y plank-avp-relay
    cmp /var/lib/plank-avp-relay/wifi/wpa.conf /tmp/wifi-before
    cmp /var/lib/plank-tablet-relay/package-retention-fixture /tmp/raw-state-before
    test ! -e /etc/systemd/network/03-plank-wifi.network
    test ! -e /usr/lib/plank-avp-relay/plank-avp-relay-wifi
    test ! -L /lib/firmware/updates/rtl_bt/rtl8851bu_fw.bin
    test ! -L /lib/firmware/updates/rtl_bt/rtl8851bu_config.bin
    test ! -e /usr/lib/plank-avp-relay/avp_relay
    test ! -e /usr/lib/plank-avp-relay/libplank_avp_relay.so
    test ! -e /usr/libexec/plank-tablet-relay
    test ! -e /usr/lib/systemd/system/plank-tablet-relay.service
    test ! -e /usr/lib/udev/rules.d/70-plank-tablet-relay.rules
    test ! -e /usr/lib/systemd/system/bluetooth.service.d/10-plank-avp-relay.conf
    test -x /usr/sbin/avahi-daemon
    grep -qx 'GOVERNOR="schedutil"' /etc/default/cpufrequtils
    cmp /var/backups/plank-avp-relay/cpufrequtils.before-schedutil /tmp/cpufrequtils-before
    # The next fixture requires an empty new namespace. Retention was
    # checked above; move only our known Wi-Fi fixture out of its way.
    mv /var/lib/plank-avp-relay/wifi/wpa.conf /tmp/wifi-retained-after-removal
    rmdir /var/lib/plank-avp-relay/wifi /var/lib/plank-avp-relay
    python3 tests/package_upgrade_fixture.py prepare "${package[0]}"
    apt-get install -y "./${package[0]}"
    python3 tests/package_upgrade_fixture.py verify
    plank-avp-relay --check-config
    ;;
  *) exit 2 ;;
esac
