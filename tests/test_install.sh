#!/bin/bash
# Runs install.sh against a made-up home folder. launchctl and pgrep are replaced, so nothing real changes.
cd "$(dirname "$0")/.." || exit 1
fail=0 n=0
ok() { if "${@:2}"; then n=$((n + 1)); else echo "failed: $1"; fail=1; fi; }
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT

mkdir -p "$t/bin" "$t/home"
printf '#!/bin/bash\necho "$*" >> "%s/launchctl.log"\n[ "$1" != print ]\n' "$t" > "$t/bin/launchctl"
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
ok "refuses while the game runs" [ "$(run plugin; echo $?)" -eq 1 ]
ok "copied nothing then" [ ! -e "$ets/plugins" ]
rm "$t/game_runs"

ok "status before" run status
ok "status sees gamepad steering" says "GAMEPAD steering"
ok "status hides names" [ "$(grep -cE "$t/home|ABC" "$t/out")" -eq 0 ]
ok "installs" run all
ok "installs twice" run all
ok "ETS2 plugin" cmp -s build/tmxffb.dylib "$ets/plugins/tmxffb.dylib"
ok "ATS plugin in a second library" cmp -s build/tmxffb.dylib "$ats/plugins/tmxffb.dylib"
ok "backup is the original" cmp -s "$t/original.sii" "$profile/controls_osx.sii.before-tmx"
ok "only three lines changed" [ "$(diff "$t/original.sii" "$profile/controls_osx.sii" | grep -c '^>')" -eq 3 ]
ok "wheel steering" grep -q 'constant c_relatsteer 0.000000"' "$profile/controls_osx.sii"

touch "$support/tmxffb/settings.ini"
ok "uninstalls" run uninstall
ok "plugins are gone" [ ! -e "$ets/plugins" ] && [ ! -e "$ats/plugins" ]
ok "controls are back" cmp -s "$t/original.sii" "$profile/controls_osx.sii"
ok "agent is gone" [ ! -e "$t/home/Library/LaunchAgents/local.tmx-switch.plist" ]
ok "settings are kept" [ -f "$support/tmxffb/settings.ini" ]
ok "uninstalls twice" run uninstall
ok "wrong option" [ "$(run bogus; echo $?)" -eq 2 ]

printf '%-12s %d checks, %s\n' install $n "$([ $fail -eq 0 ] && echo '0 failed' || echo FAILED)"
[ $fail -eq 0 ] || cat "$t/out"
exit $fail
