#!/bin/sh
# Runs every test with coverage on and prints how much of this project's own code they reach.
# Works on a copy of the project, so build/ is left alone. Needs what "make test" needs.
#   tests/coverage.sh [lowest acceptable percentage of lines]
set -eu

floor=${1:-0}
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir "$work/src" "$work/profiles"
# The Windows part is not measured, but a built proxy saves needing mingw.
(cd "$root" && tar --exclude ./.git --exclude ./build -cf - .) | (cd "$work/src" && tar -xf -)
mkdir "$work/src/build"
cp "$root"/build/*.dll "$root"/build/*.exe "$work/src/build/" 2>/dev/null || true

flags="-fprofile-instr-generate -fcoverage-mapping"
LLVM_PROFILE_FILE="$work/profiles/%m-%p.profraw"
export LLVM_PROFILE_FILE
make -C "$work/src" test CC="cc $flags" CXX="c++ $flags" \
	SWIFTFLAGS="-profile-generate -profile-coverage-mapping" >"$work/test.log" 2>&1 ||
	{ cat "$work/test.log"; exit 1; }

xcrun llvm-profdata merge -sparse "$work"/profiles/*.profraw -o "$work/all.profdata"
set --
for program in "$work"/src/build/*; do
	[ -f "$program" ] && file "$program" | grep -q 'Mach-O' || continue
	set -- "$@" -object "$program"
done
shift # llvm-cov takes the first program without -object

report=$(xcrun llvm-cov report "$@" -instr-profile="$work/all.profdata" \
	-ignore-filename-regex='(third_party|/tests/|\.h$)' 2>/dev/null)
printf '%s\n' "$report" | sed "s|$work/src/||"

lines=$(printf '%s\n' "$report" | awk '$1 == "TOTAL" { sub("%", "", $10); print $10 }')
echo "lines covered: $lines% (floor $floor%)"
awk -v have="$lines" -v want="$floor" 'BEGIN { exit !(have + 0 >= want + 0) }' ||
	{ echo "coverage fell below the floor" >&2; exit 1; }
