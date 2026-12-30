#!/usr/bin/env bash

# Synopsis:
# Build a small program with bin/build-program.sh, and keep what GHC made for
# the runner's own modules in trace/prebuilt. bin/build-program.sh copies it
# into each traced build, so GHC compiles only the student's code and the
# world's library. The Dockerfile runs this once, after trace/build.sh.

# Example:
# ./trace/prebuild.sh

set -euo pipefail

cd "$(dirname "$(realpath "${BASH_SOURCE[0]}")")"

rm -rf prebuilt warm-up
mkdir warm-up
printf 'main :: IO ()\nmain = pure ()\n' > warm-up/Main.hs
../bin/build-program.sh warm-up
if [[ ! -e warm-up/build/traced/built ]]; then
    echo "The traced build of warm-up/Main.hs failed:" >&2
    cat warm-up/build/traced-errors >&2
    exit 1
fi

# GHC compiles the student's Main.hs, and anything that imports it, each time.
mkdir prebuilt
cp -R warm-up/build/traced/. prebuilt/
rm prebuilt/built prebuilt/Main.hi prebuilt/Main.o
rm -r warm-up
