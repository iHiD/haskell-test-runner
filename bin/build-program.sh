#!/usr/bin/env bash

# Synopsis:
# Build the program in a folder, so that bin/run-program.sh can run it.

# Arguments:
# $1: path to the folder that holds the program, with Main.hs as its entry file

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as "program", and the compiler's other files in "build/".
# If a traced copy builds as well, "program" is the traced build, which sends
# @line_started and @variable_changed events (see trace/WorldsPlugin.hs).

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [[ -z "$1" ]]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.executed_lines\n' > "${INTEROP_CALLS}"
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")

cd "${1%/}" || exit 1

# stack would start GHC for us, but it takes longer to start than GHC takes to build the program.
ghc=$(echo "${STACK_ROOT:-${HOME}/.stack}"/programs/*/ghc-*/bin/ghc)
if [[ ! -x "${ghc}" ]]; then
    ghc=ghc
fi

# An earlier traced build is out of date.
rm -rf build/traced

"${ghc}" -v0 -O0 -outputdir build -o program Main.hs || exit

# Build the program again with the line tracer's plugin, which adds calls to
# Main.hs with every line where it was. Its compile errors would describe the
# inserted calls, so they stay out of the output: the build above has already
# checked the student's code. If the traced copy doesn't build, usually because
# a value has no Show instance, it is built again without the values on the
# lines GHC names, and then without any calls on the lines named next. If it
# still fails, the plain program stays, and bin/run-program.sh doesn't announce
# executed lines.
build_traced() {
    mkdir -p build/traced || return
    "${ghc}" -v0 -O0 -fforce-recomp -outputdir build/traced -package-env - \
        -package-db "${runner_dir}/trace/pkgdb/db" -package worlds-trace \
        -plugin-package worlds-plugin -fplugin=WorldsPlugin "$@" \
        -o build/traced/program Main.hs > build/traced-errors 2>&1
}

# GHC names a place as Main.hs:12:3 or Main.hs:(12,3)-(14,9).
blamed_lines() {
    grep -o 'Main\.hs:(\?[0-9]*' build/traced-errors | grep -o '[0-9]*$' | sort -un | paste -sd, -
}

if build_traced \
    || { values=$(blamed_lines) && [[ -n "${values}" ]] && build_traced "-fplugin-opt=WorldsPlugin:values=${values}"; } \
    || { all=$(blamed_lines) && [[ -n "${all}" ]] && build_traced "-fplugin-opt=WorldsPlugin:values=${values}" "-fplugin-opt=WorldsPlugin:all=${all}"; }; then
    mv build/traced/program program
    touch build/traced/built
fi
exit 0
