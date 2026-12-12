#!/bin/bash
# Run a small, explicit group of isolated test functions. Invoke as a normal
# command under set -e, never as an if/|| condition that disables errexit.
plank_parallel_tests() {
    local directory=$1 name index result=0
    local -a pids=()
    shift
    mkdir "$directory"
    for name in "$@"; do
        (
            set -euo pipefail
            SECONDS=0
            "$name"
            echo "$name passed in ${SECONDS}s"
        ) > "$directory/$name.log" 2>&1 &
        pids+=("$!")
    done
    index=0
    for name in "$@"; do
        if wait "${pids[$index]}"; then
            echo "Passed $name"
        else
            result=$?
            echo "Failed $name (exit $result)" >&2
        fi
        cat "$directory/$name.log"
        index=$((index + 1))
    done
    return "$result"
}
