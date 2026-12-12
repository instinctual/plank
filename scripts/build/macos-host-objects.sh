#!/bin/bash
# Source from a Host build after plank_macos_host_target. Each call owns a
# new directory and one flag set. Preserve input order when linking.
plank_macos_compile_objects() {
    local directory=$1 jobs=${PLANK_BUILD_JOBS:-3} compiler source object index=0
    shift
    local pid status=0
    local -a flags=() pids=()
    while [[ $# -gt 0 && $1 != -- ]]; do
        flags+=("$1")
        shift
    done
    [[ $# -gt 1 && $jobs =~ ^[1-9][0-9]*$ && $directory = /* && -n ${flags[0]:-} ]] || return 2
    shift
    if [[ -n ${PLANK_QMAKE_COMPILER_CACHE:-} ]]; then
        [[ ${GITHUB_ACTIONS:-} = true && ${RUNNER_ENVIRONMENT:-} = github-hosted &&
           ${PLANK_CI_SIGNED:-false} = false &&
           $PLANK_QMAKE_COMPILER_CACHE = "${PLANK_WORK_ROOT:?}/compiler-tools" ]] || return 2
        compiler="$PLANK_QMAKE_COMPILER_CACHE/clang"
    else
        compiler=$(xcrun --sdk macosx --find clang) || return 1
    fi
    for source in "$@"; do
        [[ $source = *.m || $source = *.c ]] || return 2
    done
    mkdir "$directory" || return 1
    PLANK_MACOS_OBJECTS=()
    for source in "$@"; do
        object="$directory/$index-${source##*/}.o"
        index=$((index + 1))
        PLANK_MACOS_OBJECTS+=("$object")
        "$compiler" "${flags[@]}" -c "$source" -o "$object" &
        pids+=("$!")
        # Keep each input and its output in the same invocation on Bash 3.2.
        # Drain even a failed batch before returning or starting more work.
        if (( index % jobs == 0 || index == $# )); then
            for pid in "${pids[@]}"; do
                wait "$pid" || status=$?
            done
            [[ $status == 0 ]] || return "$status"
            pids=()
        fi
    done
    for object in "${PLANK_MACOS_OBJECTS[@]}"; do
        [[ -s $object ]] || { echo "Missing object: $object" >&2; return 1; }
    done
}
