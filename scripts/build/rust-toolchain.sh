#!/usr/bin/env bash
# Select the repository's exact release even when a build starts outside the checkout.
plank_rust_channel() {
    local version
    version=$(sed -nE 's/^[[:space:]]*channel[[:space:]]*=[[:space:]]*"([0-9]+\.[0-9]+\.[0-9]+)"[[:space:]]*$/\1/p' "$1/rust-toolchain.toml") || return 1
    if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "Expected one exact channel in $1/rust-toolchain.toml" >&2
        return 1
    fi
    printf '%s\n' "$version"
}

plank_require_rust() {
    local tool
    RUSTUP_TOOLCHAIN=$(plank_rust_channel "$1") || return 1
    export RUSTUP_TOOLCHAIN
    for tool in rustc cargo; do
        if [[ $("$tool" --version) != "$tool $RUSTUP_TOOLCHAIN "* ]]; then
            echo "PLANK requires $tool $RUSTUP_TOOLCHAIN" >&2
            return 1
        fi
    done
}
