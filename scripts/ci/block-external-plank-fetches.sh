#!/usr/bin/env bash
# Run after checkout on disposable builders. Upstream archives and crates remain available.
set -euo pipefail
for owner in instinctual cnoellert; do
    for prefix in "https://github.com/$owner/" "git@github.com:$owner/" "ssh://git@github.com/$owner/"; do
        git config --global --add url.file:///dev/null/plank-source-must-be-in-tree/.insteadOf "$prefix"
    done
done
