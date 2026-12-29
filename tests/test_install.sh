#!/bin/bash
# Runs install.sh against a made-up home folder. launchctl and pgrep are replaced, so nothing real changes.
cd "$(dirname "$0")/.." || exit 1
fail=0 n=0
ok() { if "${@:2}"; then n=$((n + 1)); else echo "failed: $1"; fail=1; fi; }
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

mkdir -p "$t/bin" "$t/home"
cat > "$t/bin/launchctl" <<STUB
#!/bin/bash
echo "\$*" >> "$t/launchctl.log"
case \$1 in
bootstrap) touch "$t/job.\$(basename "\$3" .plist)" ;;
bootout) rm -f "$t/job.\${2##*/}" ;;
print) [ -f "$t/job.\${2##*/}" ] ;;
esac
STUB
printf '#!/bin/bash\n[ -f "%s/game_runs" ]\n' "$t" > "$t/bin/pgrep"
chmod +x "$t/bin/launchctl" "$t/bin/pgrep"
run() { HOME="$t/home" PATH="$t/bin:$PATH" ./install.sh "$@" > "$t/out" 2>&1; }
says() { grep -qF -- "$1" "$t/out"; }

support="$t/home/Library/Application Support"
ok "works without the games" run all
ok "says they are missing" says "ETS2 and ATS not found"
ok "agent is started" grep -q "bootstrap gui/" "$t/launchctl.log"
ok "agent file is valid" plutil -lint -s "$t/home/Library/LaunchAgents/local.tmx-switch.plist"

ets="$support/Steam/steamapps/common/Euro Truck Simulator 2/Euro Truck Simulator 2.app/Contents/MacOS"
ats="$t/other disk/steamapps/common/American Truck Simulator/American Truck Simulator.app/Contents/MacOS"
profile="$support/Euro Truck Simulator 2/steam_profiles/ABC"
mkdir -p "$ets" "$ats" "$profile"
printf '"libraryfolders"\n{\n\t"0"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n\t"1"\n\t{\n\t\t"path"\t\t"%s"\n\t}\n}\n' \
    "$support/Steam" "$t/other disk" > "$support/Steam/steamapps/libraryfolders.vdf"
cat > "$profile/controls_osx.sii" <<'SII'
 config_lines[35]: "constant c_rsteersens 0.400000"
 config_lines[36]: "constant c_asteersens 2.400000"
 config_lines[40]: "constant c_relatsteer 1.000000"
 config_lines[41]: "constant c_ff_enabled 1.000000"
SII
cp "$profile/controls_osx.sii" "$t/original.sii"

touch "$t/game_runs"
ok "refuses while the game runs" [ "$(run all; echo $?)" -eq 1 ]
ok "copied nothing then" [ ! -e "$ets/plugins" ]
rm "$t/game_runs"

ok "status before" run status
ok "status sees gamepad steering" says "GAMEPAD steering"
ok "status hides names" [ "$(grep -cE "$t/home|ABC" "$t/out")" -eq 0 ]
ok "installs" run all
ok "installs twice" run all
ok "lists both games" run games
ok "ETS2 is listed" grep -q "^ets2	Euro Truck Simulator 2	.*	installed$" "$t/out"
ok "agent is listed" says "agent	running"
ok "ETS2 plugin" cmp -s build/tmxffb.dylib "$ets/plugins/tmxffb.dylib"
ok "ATS plugin in a second library" cmp -s build/tmxffb.dylib "$ats/plugins/tmxffb.dylib"
ok "backup is the original" cmp -s "$t/original.sii" "$profile/controls_osx.sii.before-tmx"
ok "only three lines changed" [ "$(diff "$t/original.sii" "$profile/controls_osx.sii" | grep -c '^>')" -eq 3 ]
ok "wheel steering" grep -q 'constant c_relatsteer 0.000000"' "$profile/controls_osx.sii"

touch "$support/tmxffb/settings.ini"
ok "uninstalls" run uninstall
ok "plugins are gone" [ ! -e "$ets/plugins" ] && [ ! -e "$ats/plugins" ]
ok "controls are back" cmp -s "$t/original.sii" "$profile/controls_osx.sii"
ok "background programs are gone" [ -z "$(ls "$t/home/Library/LaunchAgents")" ]
ok "settings are kept" [ -f "$support/tmxffb/settings.ini" ]
ok "uninstalls twice" run uninstall
# Windows games. A made-up Wine DLL: what the installers look at is the marker and the machine type.
fake_dll() { { printf 'MZ'; head -c 58 /dev/zero; printf '\200\0\0\0Wine builtin DLL'; head -c 48 /dev/zero; printf 'PE\0\0\144\206'; } > "$1"; }
[ -f build/t150-dinput8.dll ] || { mkdir -p build; { fake_dll /dev/stdout | sed 's/Wine builtin/T150_ENDPOINT/'; } > build/t150-dinput8.dll; fake_proxy=1; }
cx="$t/CrossOver" bottle="$support/CrossOver/Bottles/My games" wine="$t/wine/bin/wine" prefix="$t/Prefixes/Rally"
mkdir -p "$cx/bin" "$cx/lib/wine/x86_64-windows" "$(dirname "$wine")" "$t/wine/lib/wine/x86_64-windows" "$support/heroic/GamesConfig"
fake_dll "$cx/lib/wine/x86_64-windows/dinput8.dll"
fake_dll "$t/wine/lib/wine/x86_64-windows/dinput8.dll"
for w in "$cx/bin/wine" "$wine"; do printf '#!/bin/bash\necho "$WINEPREFIX $*" >> "%s/wine.log"\n' "$t" > "$w"; chmod +x "$w"; done
for d in "$bottle" "$prefix"; do mkdir -p "$d/drive_c/windows/system32"; fake_dll "$d/drive_c/windows/system32/dinput8.dll"; done
touch "$bottle/cxbottle.conf"
printf '{"game1": {"winePrefix": "%s", "wineVersion": {"bin": "%s", "type": "wine"}}, "version": "v0"}' "$prefix" "$wine" > "$support/heroic/GamesConfig/game1.json"
export CX_ROOT="$cx" BOTTLE_ROOT="$support/CrossOver/Bottles"
ok "lists Windows games" run games
ok "bottle found" says "crossover	My games	$bottle	missing"
ok "Heroic game found" says "prefix	Rally	$prefix	missing"
for kind in crossover prefix; do
    if [ $kind = prefix ]; then d=$prefix; else d=$bottle; fi
    sys="$d/drive_c/windows/system32"
    rm -f "$t/wine.log"
    ok "$kind: sets up" run add $kind "$d"
    ok "$kind: proxy" cmp -s build/t150-dinput8.dll "$sys/dinput8.dll"
    ok "$kind: Wine's own beside it" grep -aq "Wine builtin" "$sys/dinput8_orig.dll"
    ok "$kind: override" grep -q "DllOverrides.*native,builtin" "$t/wine.log"
    ok "$kind: service started" grep -q "bootstrap.*tmx-ffb" "$t/launchctl.log"
    ok "$kind: again" run add $kind "$d"
    ok "$kind: still Wine's own beside it" grep -aq "Wine builtin" "$sys/dinput8_orig.dll"
    ok "$kind: removes" run remove $kind "$d"
    ok "$kind: Wine's own is back" grep -aq "Wine builtin" "$sys/dinput8.dll"
    ok "$kind: nothing left" [ ! -e "$sys/dinput8_orig.dll" ]
done
ok "Windows games start at half strength" grep -qx -- "-s 5000" "$support/tmxffb/windows.conf"
ok "service file is valid" plutil -lint -s "$t/home/Library/LaunchAgents/local.tmx-ffb.plist"
echo "somebody else's" > "$prefix/drive_c/windows/system32/dinput8.dll"
ok "does not touch another tool's file" [ "$(run add prefix "$prefix"; echo $?)" -eq 1 ]
ok "it is still there" grep -q "somebody else's" "$prefix/drive_c/windows/system32/dinput8.dll"
[ -z "${fake_proxy:-}" ] || rm build/t150-dinput8.dll

ok "wrong option" [ "$(run bogus; echo $?)" -eq 2 ]

printf '%-12s %d checks, %s\n' install $n "$([ $fail -eq 0 ] && echo '0 failed' || echo FAILED)"
[ $fail -eq 0 ] || cat "$t/out"
exit $fail
