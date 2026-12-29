#!/usr/bin/env bash
# Sourced from the checkout root after validating the private store.
# Product builds and standalone tests must use exactly the same image tag.
if [[ ! -O ${XDG_RUNTIME_DIR:-/} ]]; then
  export XDG_RUNTIME_DIR=/run/user/$(id -u)
  if [[ ! -O $XDG_RUNTIME_DIR ]]; then
    export XDG_RUNTIME_DIR="$store/runtime"
    mkdir -p -m 700 "$XDG_RUNTIME_DIR"
  fi
fi
unset DBUS_SESSION_BUS_ADDRESS
pod() {
  podman --root "$store/cache/overlay-store" --runroot "$store/run-overlay" \
    --cgroup-manager=cgroupfs --storage-driver=overlay \
    --storage-opt=overlay.mount_program=/usr/bin/fuse-overlayfs "$@"
}
arch=amd64
case $product in
  linux-host) base=docker.io/rockylinux/rockylinux@sha256:53f4c6dcb34e1403bd93207351f0af9a593610faeb7165cb8a037346765199b0 ;;
  relay-arm64) arch=arm64; base=docker.io/library/debian@sha256:419b787bd9e8f8f0228a16dfcac9bf92cdeb73516777577dd78d8d2525af146c ;;
  linux-client|relay-amd64) base=docker.io/library/ubuntu@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd ;;
  *) echo "Unknown product image" >&2; exit 2 ;;
esac
run=(--group-add keep-groups --cgroups=disabled --arch "$arch" --shm-size=1g
     --tmpfs /tmp:rw,exec,nosuid,nodev,mode=1777,size=6g)
recipes=(scripts/build/local/prepare-image.sh scripts/ci/install-linux-deps.sh
         scripts/build/host-cuda.sh scripts/ci/ubuntu-apt.conf)
fingerprint=$( { echo "$base"; sha256sum "${recipes[@]}"; } | sha256sum | cut -c1-20)
image="localhost/plank1-$product:$fingerprint"
