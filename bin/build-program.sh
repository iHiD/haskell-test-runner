#!/usr/bin/env bash

# Synopsis:
# Build the program in a folder, so that bin/run-program.sh can run it.

# Arguments:
# $1: path to the folder that holds the program, with Main.hs as its entry file

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as "program", and the compiler's other files in "build/".
# If the code doesn't compile, one @error_raised event for each error goes to the calls pipe.
# If the traced copy builds, "program" is the traced build, which sends
# @line_started and @variable_changed events (see trace/WorldsPlugin.hs).

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [[ -z "$1" ]]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' > "${INTEROP_CALLS}"
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")

cd "${1%/}" || exit 1

# stack would start GHC for us, but it takes longer to start than GHC takes to build the program.
ghc=$(echo "${STACK_ROOT:-${HOME}/.stack}"/programs/*/ghc-*/bin/ghc)
if [[ ! -x "${ghc}" ]]; then
    ghc=ghc
fi

# WorldsMain.run runs the student's main, and sends any exception that escapes it as events.
# GHC finds the Prelude and System.IO in program/stdout before base's, so each print sends its line.
mkdir -p build || exit 1
cp "${runner_dir}/program/WorldsMain.hs" build/WorldsMain.hs || exit 1
flags=(-v0 -O0 -i -i. -ibuild -i"${runner_dir}/program/stdout" -main-is WorldsMain.run)

# The traced program is built with the line tracer's plugin, which adds calls to
# Main.hs with every line where it was. Its compile errors would describe the
# inserted calls, so they stay out of the output. GHC loads the plugin straight
# from its shared library, which is quicker than loading it from its package,
# and links the program to shared libraries, which is quicker than linking it
# statically. trace/prebuild.sh has already built the runner's own modules with
# these flags into trace/prebuilt, so GHC compiles only the student's code and
# the world's library. The arguments are the plugin's options, such as values=12,15.
plugin=$(echo "${runner_dir}"/trace/obj/worlds-plugin/libHSworlds-plugin-*.so)
build_traced() {
    local options=""
    (( $# == 0 )) || options=$(printf '"%s",' "$@")
    rm -rf build/traced && mkdir -p build/traced || return
    if [[ -d "${runner_dir}/trace/prebuilt" ]]; then
        cp -R "${runner_dir}/trace/prebuilt/." build/traced/ || return
    fi
    "${ghc}" "${flags[@]}" -dynamic -outputdir build/traced -package-env - \
        -package-db "${runner_dir}/trace/pkgdb/db" -package worlds-trace \
        "-fplugin-library=${plugin};worlds-plugin-0.1;WorldsPlugin;[${options%,}]" \
        -o build/traced/program Main.hs build/WorldsMain.hs > build/traced-errors 2>&1
}

# The first traced build runs while the plain build below checks the student's code.
build_traced &
traced=$!

# This build checks the student's code on its own, so its warnings and errors describe that code.
"${ghc}" -v0 -O0 -outputdir build -no-link Main.hs
exit_code=$?
if (( exit_code != 0 )); then
    # GHC stops at the first file with errors, so building again to read them as JSON is quick.
    if [ -n "${INTEROP_CALLS:-}" ]; then
        "${ghc}" -v0 -O0 -outputdir build -no-link -ddump-json Main.hs 2>&1 \
            | jq -R -r -f "${runner_dir}/bin/compile-errors.jq" >> "${INTEROP_CALLS}"
    fi
    # The traced build fails on the same code, usually by now.
    wait "${traced}"
    exit "${exit_code}"
fi

# GHC names a place as Main.hs:12:3 or Main.hs:(12,3)-(14,9).
blamed_lines() {
    grep -o 'Main\.hs:(\?[0-9]*' build/traced-errors | grep -o '[0-9]*$' | sort -un | paste -sd, -
}

# If the traced copy doesn't build, usually because a value has no Show instance,
# it is built again without the values on the lines GHC names, and then without
# any calls on the lines named next.
if wait "${traced}" \
    || { values=$(blamed_lines) && [[ -n "${values}" ]] && build_traced "values=${values}"; } \
    || { all=$(blamed_lines) && [[ -n "${all}" ]] && build_traced "values=${values}" "all=${all}"; }; then
    mv build/traced/program program
    touch build/traced/built
    exit 0
fi

# If it still fails, the plain program is built, and bin/run-program.sh doesn't announce executed lines.
"${ghc}" "${flags[@]}" -outputdir build -o program Main.hs build/WorldsMain.hs || exit
exit 0
