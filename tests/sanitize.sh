#!/bin/sh
# Runs every test with AddressSanitizer and UndefinedBehaviorSanitizer in everything: the tools,
# the ETS2 plugin, the Windows-games service and the control panel's logic. "make test" only
# puts them in the small C tests. Works on a copy of the project, so build/ is left alone.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# A built Windows part saves needing mingw.
(cd "$root" && tar --exclude ./.git --exclude ./build -cf - .) | (cd "$work" && tar -xf -)
mkdir "$work/build"
cp "$root"/build/*.dll "$root"/build/*.exe "$work/build/" 2>/dev/null || true

flags="-g -fsanitize=address,undefined -fno-sanitize-recover=all"
SANITIZED=1 make -C "$work" test CC="cc $flags" CXX="c++ $flags" SWIFTFLAGS="-sanitize=address"
