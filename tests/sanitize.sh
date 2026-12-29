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
# Reports go to files: several tests expect a program to fail and throw its output away,
# so a report on stderr could pass unseen. One path for both, as they share a runtime.
mkdir "$work/reports"
ASAN_OPTIONS="log_path=$work/reports/report"
UBSAN_OPTIONS="$ASAN_OPTIONS"
export ASAN_OPTIONS UBSAN_OPTIONS
status=0
SANITIZED=1 make -C "$work" test CC="cc $flags" CXX="c++ $flags" SWIFTFLAGS="-sanitize=address" || status=$?

for report in "$work"/reports/*; do
	[ -f "$report" ] || continue
	cat "$report" >&2
	status=1
done
exit $status
