#!/usr/bin/env bash

# Synopsis:
# Build the program in a folder, so that bin/run-program.sh can run it.

# Arguments:
# $1: path to the folder that holds the program, with Main.hs as its entry file

# Output:
# The compiler's output, error output and exit code.
# The built program is left in the folder as "program", and the compiler's other files in "build/".

# Example:
# ./bin/build-program.sh path/to/program/folder/

if [[ -z "$1" ]]; then
    echo "usage: ./bin/build-program.sh path/to/program/folder/" >&2
    exit 1
fi

if [ -n "${INTEROP_CALLS:-}" ]; then
    printf '@launched\ttests.results_per_test\tprograms.stdout\tprograms.stdout_per_line\n' > "${INTEROP_CALLS}"
fi

runner_dir=$(dirname "$(dirname "$(realpath "${BASH_SOURCE[0]}")")")

cd "${1%/}" || exit 1

# stack would start GHC for us, but it takes longer to start than GHC takes to build the program.
ghc=$(echo "${STACK_ROOT:-${HOME}/.stack}"/programs/*/ghc-*/bin/ghc)
if [[ ! -x "${ghc}" ]]; then
    ghc=ghc
fi

# GHC finds the Prelude and System.IO in program/stdout before base's, so each print sends its line.
exec "${ghc}" -v0 -O0 -outputdir build -i -i. -i"${runner_dir}/program/stdout" -o program Main.hs
