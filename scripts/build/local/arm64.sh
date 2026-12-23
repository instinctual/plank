#!/usr/bin/env bash
# Sourced by local-linux.sh. Register the ARM64 interpreter only inside the
# rootless user namespace and only while a relay build holds its product lock.
start_emulator() {
  local tools="$store/cache/emulation"
  local program="$tools/usr/bin/qemu-aarch64"
  mkdir -p "$tools"
  if [[ ! -x $program || ! -s $tools/binfmt.conf ]]; then
    pod run --rm --cgroups=disabled --group-add keep-groups -w /emu -v "$tools:/emu" \
      docker.io/library/ubuntu@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd \
      bash -euc '
        apt-get update
        apt-get download qemu-user
        dpkg-deb --fsys-tarfile qemu-user*.deb | tar --no-same-owner -x \
          ./usr/bin/qemu-aarch64 ./usr/share/qemu/binfmt.d/qemu-aarch64.conf
        cp usr/share/qemu/binfmt.d/qemu-aarch64.conf binfmt.conf
        rm qemu-user*.deb'
  fi
  emulator_dir=$(mktemp -d "$store/binfmt-XXXXXXXX")
  pod unshare bash -euc '
    mount -t binfmt_misc binfmt_misc "$1"
    sed -E "s|:qemu-aarch64:|:plank1-aarch64:|;s|:/[^:]*:.*$|:$2:F|" "$3" >"$1/register"
    grep -Fxq "interpreter $2" "$1/plank1-aarch64"
    touch "$1.ready"
    while [[ -f $1.ready ]] && kill -0 "$4" 2>/dev/null; do sleep 1; done
    echo -1 >"$1/plank1-aarch64"
    umount "$1"
  ' -- "$emulator_dir" "$program" "$tools/binfmt.conf" "$$" &
  emulator_pid=$!
  trap 'rm -f "$emulator_dir.ready"; wait "$emulator_pid" || true; rmdir "$emulator_dir"' EXIT
  for _ in {1..100}; do
    [[ ! -e $emulator_dir.ready ]] || return 0
    kill -0 "$emulator_pid" || return 1
    sleep 0.1
  done
  echo 'Timed out starting the ARM64 emulator' >&2
  return 1
}
