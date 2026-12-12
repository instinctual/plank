#!/bin/bash
# Source from a Host build after plank_macos_host_target. Each call owns a
# new directory and one flag set. Preserve input order when linking.
plank_macos_compile_objects() {
    local directory=$1 jobs=${PLANK_BUILD_JOBS:-3} compiler source object index=0
    shift
    local -a flags=() arguments=()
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
    mkdir "$directory" || return 1
    PLANK_MACOS_OBJECTS=()
    for source in "$@"; do
        [[ $source = *.m || $source = *.c ]] || return 2
        object="$directory/$index-${source##*/}.o"
        index=$((index + 1))
        PLANK_MACOS_OBJECTS+=("$object")
        arguments+=("$source" -o "$object")
    done
    # BSD xargs waits for every compiler and reports any failed child.
    printf '%s\0' "${arguments[@]}" |
        xargs -0 -n 3 -x -P "$jobs" "$compiler" "${flags[@]}" -c || return 1
    for object in "${PLANK_MACOS_OBJECTS[@]}"; do
        [[ -s $object ]] || { echo "Missing object: $object" >&2; return 1; }
    done
}
