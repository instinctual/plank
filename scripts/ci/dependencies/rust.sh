#!/usr/bin/env bash
# Toolchain only: crate downloads have their own cache and bootstrap.
set -euo pipefail
target=${1:?Rust target triple}
export CARGO_HOME="$PLANK_CARGO_ROOT" RUSTUP_HOME="$PLANK_RUSTUP_ROOT"
export PATH="$CARGO_HOME/bin:$PATH"
source "$PLANK_SOURCE_ROOT/scripts/build/rust-toolchain.sh"
channel=$(plank_rust_channel "$PLANK_SOURCE_ROOT")
if [[ ! -x "$CARGO_HOME/bin/rustup" ]]; then
  installer="$PLANK_DEP_ROOT/rustup-bootstrap"
  mkdir -p "$installer"
  curl --fail --location "https://static.rust-lang.org/rustup/archive/1.29.2/$target/rustup-init" -o "$installer/rustup-init"
  curl --fail --location "https://static.rust-lang.org/rustup/archive/1.29.2/$target/rustup-init.sha256" -o "$installer/rustup-init.sha256"
  if [[ $target == *linux* ]]; then
    (cd "$installer"; sha256sum -c rustup-init.sha256)
  else
    (cd "$installer"; shasum -a 256 -c rustup-init.sha256)
  fi
  chmod 0755 "$installer/rustup-init"
  RUSTUP_INIT_SKIP_PATH_CHECK=yes "$installer/rustup-init" -y --no-modify-path --profile minimal --default-toolchain "$channel"
fi
plank_require_rust "$PLANK_SOURCE_ROOT"
# Verify both build revisions against rustup's installed release manifest.
# Cargo's package version in that manifest differs from its displayed version.
manifest="$(rustc --print sysroot)/lib/rustlib/multirust-channel-manifest.toml"
for tool in rustc cargo; do
  revision=$(awk -F'"' -v section="[pkg.$tool]" '$0 == section { getline; print $2 }' "$manifest")
  if [[ $revision != *' ('*')' || $("$tool" --version) != "$tool $channel ${revision#* }" ]]; then
    echo "$tool does not match the Rust $channel release manifest" >&2
    exit 1
  fi
done
