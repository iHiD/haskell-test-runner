#!/usr/bin/env bash

# Synopsis:
# Build the program in a folder, so that bin/run-program.sh can run it.

# Arguments:
# $1: path to the folder that holds the program, with Main.hs as its entry file

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as "program", and the compiler's other files in "build/".
# If the code doesn't compile, one @error_raised event for each error goes to the calls pipe.

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [[ -z "$1" ]]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.structured_errors\n' > "${INTEROP_CALLS}"
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")

cd "${1%/}" || exit 1

# stack would start GHC for us, but it takes longer to start than GHC takes to build the program.
ghc=$(echo "${STACK_ROOT:-${HOME}/.stack}"/programs/*/ghc-*/bin/ghc)
if [[ ! -x "${ghc}" ]]; then
    ghc=ghc
fi

# This first build checks the student's code on its own, so its errors describe that code.
"${ghc}" -v0 -O0 -outputdir build -no-link Main.hs
exit_code=$?
if (( exit_code != 0 )); then
    # GHC stops at the first file with errors, so building again to read them as JSON is quick.
    if [ -n "${INTEROP_CALLS:-}" ]; then
        "${ghc}" -v0 -O0 -outputdir build -no-link -ddump-json Main.hs 2>&1 \
            | jq -R -r -f "${runner_dir}/bin/compile-errors.jq" > "${INTEROP_CALLS}"
    fi
    exit "${exit_code}"
fi

# WorldsMain.run runs the student's main, and sends any exception that escapes it as events.
cp "${runner_dir}/program/WorldsMain.hs" build/WorldsMain.hs || exit 1
exec "${ghc}" -v0 -O0 -outputdir build -ibuild -main-is WorldsMain.run -o program Main.hs build/WorldsMain.hs
