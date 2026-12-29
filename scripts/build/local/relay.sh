#!/usr/bin/env bash
set -euo pipefail
test -f /run/.containerenv
umask 022
cd /plank/source
export PLANK_DEB_BUILD_ROOT=/plank/work/deb
arch=${2:?architecture required}
test "$(dpkg --print-architecture)" = "$arch"
case "$arch/$(uname -m)" in amd64/x86_64|arm64/aarch64) ;; *) exit 2 ;; esac
case $1 in
  package)
    apps/avp-relay/scripts/build-relay-deb.sh
    bash scripts/ci/test-relay-deb.sh package "$arch"
    ;;
  install)
    printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
    chmod 755 /usr/sbin/policy-rc.d
    for config in /etc/dpkg/dpkg.cfg.d/*; do
      test -f "$config" || continue
      sed -i '\|^path-exclude=/usr/share/doc/|d' "$config"
    done
    apt-get -o Acquire::Retries=3 update
    apt-get install -y --no-install-recommends ca-certificates git python3
    PLANK_LOCAL_CONTAINER=relay-install bash scripts/ci/test-relay-deb.sh install "$arch"
    source /etc/os-release
    package=(apps/avp-relay/artifacts/deb/"$(<packaging/VERSION)"/"$ID-$VERSION_ID"/"$arch"/plank-avp-relay_*.deb)
    python3 scripts/package/collect-package.py --source-root "$PWD" --product avp-relay \
      --platform linux --architecture "$arch" --target-os "$ID-$VERSION_ID" \
      --branch "$PLANK_BUILD_BRANCH" --package "${package[0]}" --validation passed --validation-level full \
      --output-root /plank/packages
    ;;
  *) exit 2 ;;
esac
