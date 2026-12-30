#!/usr/bin/env bash

# Synopsis:
# Build the line tracer's two packages, worlds-trace (the calls the program
# makes) and worlds-plugin (the GHC plugin that adds them), into trace/pkgdb.
# The Dockerfile runs this once. bin/build-program.sh uses the result.

# Example:
# ./trace/build.sh

set -euo pipefail

cd "$(dirname "$(realpath "${BASH_SOURCE[0]}")")"

ghc=$(echo "${STACK_ROOT:-${HOME}/.stack}"/programs/*/ghc-*/bin/ghc)
if [[ ! -x "${ghc}" ]]; then
    ghc=$(command -v ghc)
fi
ghc_pkg="$(dirname "${ghc}")/ghc-pkg"
version=$("${ghc}" --numeric-version)
dir=$(pwd)

rm -rf obj pkgdb
mkdir obj pkgdb
"${ghc_pkg}" init pkgdb/db

# GHC loads a plugin as a shared library, and links the tracer's calls into the program.
build() {
    local name=$1 module=$2
    shift 2
    "${ghc}" -v0 -O0 -fPIC -dynamic-too -this-unit-id "${name}-0.1" -package-env - \
        -odir "obj/${name}" -hidir "obj/${name}" -no-link "${module}.hs" "$@"
    ar rcs "obj/${name}/libHS${name}-0.1.a" "obj/${name}/${module}.o"
    "${ghc}" -v0 -shared -dynamic -o "obj/${name}/libHS${name}-0.1-ghc${version}.so" "obj/${name}/${module}.dyn_o" "$@"
}

register() {
    local name=$1 module=$2
    shift 2
    {
        echo "name: ${name}"
        echo "version: 0.1"
        echo "id: ${name}-0.1"
        echo "key: ${name}-0.1"
        echo "exposed: True"
        echo "exposed-modules: ${module}"
        echo "import-dirs: ${dir}/obj/${name}"
        echo "library-dirs: ${dir}/obj/${name}"
        echo "dynamic-library-dirs: ${dir}/obj/${name}"
        echo "hs-libraries: HS${name}-0.1"
        echo "depends: $(for p in "$@"; do "${ghc_pkg}" field "${p}" id --simple-output; done | tr '\n' ' ')"
    } > "obj/${name}.conf"
    "${ghc_pkg}" --package-db pkgdb/db register "obj/${name}.conf" > /dev/null
}

build worlds-trace WorldsTrace
register worlds-trace WorldsTrace base

build worlds-plugin WorldsPlugin -package ghc -package containers
register worlds-plugin WorldsPlugin base ghc containers
