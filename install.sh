#!/bin/bash
# Installs the TMX driver for the current user. No root, no SIP changes, no system extension.
# The control panel runs this too, from inside its app, where everything is built already.
set -eu
cd "$(dirname "$0")"

usage='usage: ./install.sh [command]

  all              gets the wheel ready on plug-in, and sets up ETS2 and ATS. The default
  app              builds TMX Control Panel and puts it into ~/Applications
  games            lists the games and Windows bottles it can set up
  add KIND PATH    sets one of them up, as listed by "games"
  remove KIND PATH takes it out again
  controls         sets the ETS2 and ATS profiles to wheel steering
  agent, agent-off        the program that switches the wheel to joystick mode
  service, service-off    force feedback for Windows games
  status           shows what is installed and whether the wheel is found
  uninstall        removes everything except your settings'

domain="gui/$(id -u)"
support="$HOME/Library/Application Support"
home_dir="$support/tmxffb"
agents="$HOME/Library/LaunchAgents"
logs="$HOME/Library/Logs"
switch_job=local.tmx-switch
service_job=local.tmx-ffb
constants="c_relatsteer c_rsteersens c_asteersens"

say() { printf '%s\n' "$*"; }
die() { printf '%s\n' "$*" >&2; exit 1; }

# Prints where a built file is, after building it if this is the source folder.
built() {
    if [ -d bin ]; then
        [ -f "bin/$1" ] || die "This copy of the app is incomplete: bin/$1 is missing."
        say "bin/$1"
        return
    fi
    xcode-select -p >/dev/null 2>&1 || die "Run this first, then try again: xcode-select --install"
    if [ "$1" = t150-dinput8.dll ] && ! command -v x86_64-w64-mingw32-gcc >/dev/null; then
        [ -f "build/$1" ] || die "Building the Windows part needs mingw: brew install mingw-w64. Or use the ready-made app."
    else
        make -s "build/$1" >&2
    fi
    say "build/$1"
}

need_game_closed() {
    if pgrep -xq eurotrucks2 || pgrep -xq amtrucks; then die "Quit the game first."; fi
}

# ---- ETS2 and ATS

# Prints "kind, name, program folder" of every installed copy, in all Steam libraries.
mac_games() {
    local library kind name dir
    { say "$support/Steam"; sed -nE 's/^[[:space:]]*"path"[[:space:]]+"(.*)"/\1/p' \
        "$support/Steam/steamapps/libraryfolders.vdf" 2>/dev/null; } | sort -u | while IFS= read -r library; do
        for kind in ets2 ats; do
            if [ $kind = ets2 ]; then name="Euro Truck Simulator 2"; else name="American Truck Simulator"; fi
            dir="$library/steamapps/common/$name/$name.app/Contents/MacOS"
            if [ -d "$dir" ]; then printf '%s\t%s\t%s\n' "$kind" "$name" "$dir"; fi
        done
    done
}

profiles() {
    local f
    for f in "$support/Euro Truck Simulator 2"/*profiles/*/controls_osx.sii \
             "$support/American Truck Simulator"/*profiles/*/controls_osx.sii; do
        if [ -f "$f" ]; then say "$f"; fi
    done
}

get_constant() { sed -nE "s/.*constant $2 ([0-9.]+).*/\\1/p" "$1"; }
set_constant() { sed -E -i '' "s/(constant $2) [0-9.]+/\\1 $3/" "$1"; }

add_plugin() {
    local dir=$1 plugin
    need_game_closed
    [ -d "$dir" ] || die "Not found: $dir"
    plugin=$(built tmxffb.dylib)
    if ! mkdir -p "$dir/plugins" || ! cp "$plugin" "$dir/plugins/tmxffb.dylib.new"; then
        die "macOS blocked this. Allow the app you used for this in System Settings > Privacy & Security > App Management."
    fi
    mv "$dir/plugins/tmxffb.dylib.new" "$dir/plugins/tmxffb.dylib"
    say "plugin: installed in $dir/plugins"
}

remove_plugin() {
    need_game_closed
    rm -f "$1/plugins/tmxffb.dylib"
    rmdir "$1/plugins" 2>/dev/null || true
}

set_controls() {
    need_game_closed
    local f found=
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        found=1
        [ -f "$f.before-tmx" ] || cp -p "$f" "$f.before-tmx"
        set_constant "$f" c_relatsteer 0.000000 # the truck follows the wheel's position, not its speed
        set_constant "$f" c_rsteersens 1.000000 # no delay
        set_constant "$f" c_asteersens 6.000000
        say "controls: wheel steering set in $f"
    done <<<"$(profiles)"
    [ -n "$found" ] || say "Note: ETS2 and ATS have no profile yet. Start the game once, then set it up again."
}

restore_controls() {
    local f c
    while IFS= read -r f; do
        if [ -z "$f" ] || [ ! -f "$f.before-tmx" ]; then continue; fi
        for c in $constants; do set_constant "$f" "$c" "$(get_constant "$f.before-tmx" "$c")"; done
        rm -f "$f.before-tmx"
    done <<<"$(profiles)"
}

# ---- Windows games

crossover_root() {
    local app
    if [ -n "${CX_ROOT:-}" ]; then say "$CX_ROOT"; return; fi
    for app in /Applications/CrossOver.app "$HOME/Applications/CrossOver.app"; do
        if [ -d "$app" ]; then say "$app/Contents/SharedSupport/CrossOver"; return; fi
    done
}

crossover_bottles() {
    local root=${BOTTLE_ROOT:-} d
    [ -n "$root" ] || root=$(defaults read com.codeweavers.CrossOver BottleDir 2>/dev/null) || root=
    # shellcheck disable=SC2088 # CrossOver stores a literal tilde
    case $root in
    "~/"*) root="$HOME/${root#*/}" ;;
    "") root="$support/CrossOver/Bottles" ;;
    esac
    for d in "$root"/*; do
        if [ -f "$d/cxbottle.conf" ]; then printf 'crossover\t%s\t%s\n' "${d##*/}" "$d"; fi
    done
}

# Prints "prefix, name, folder, wine program" of every game that Heroic runs with its own Wine.
heroic_prefixes() {
    local f id prefix wine
    for f in "$support/heroic/GamesConfig"/*.json; do
        [ -f "$f" ] || continue
        id=$(basename "$f" .json)
        prefix=$(plutil -extract "$id.winePrefix" raw -o - "$f" 2>/dev/null) || continue
        wine=$(plutil -extract "$id.wineVersion.bin" raw -o - "$f" 2>/dev/null) || continue
        if [ -d "$prefix/drive_c/windows/system32" ] && [ -x "$wine" ]; then
            printf 'prefix\t%s\t%s\t%s\n' "${prefix##*/}" "$prefix" "$wine"
        fi
    done
}

is_proxy() { LC_ALL=C grep -aq T150_ENDPOINT "$1" 2>/dev/null; }
is_wines() { head -c 128 "$1" 2>/dev/null | LC_ALL=C grep -aEq 'Wine (builtin|placeholder) DLL'; }

run_wine() { # PREFIX WINE ARGUMENTS
    local prefix=$1 wine=$2
    shift 2
    WINEPREFIX="$prefix" WINEDEBUG=-all "$wine" "$@" >/dev/null 2>&1
}

add_prefix() {
    local prefix=$1 wine sys builtin proxy
    wine=$(heroic_prefixes | awk -F '\t' -v p="$prefix" '$3 == p { print $4; exit }')
    [ -n "$wine" ] || die "Heroic does not list $prefix any more."
    sys="$prefix/drive_c/windows/system32"
    builtin="$(dirname "$wine")/../lib/wine/x86_64-windows/dinput8.dll"
    is_wines "$builtin" || die "This Wine has no 64-bit dinput8.dll where it should be: $builtin"
    if [ -f "$sys/dinput8.dll" ] && ! is_proxy "$sys/dinput8.dll" && ! is_wines "$sys/dinput8.dll"; then
        die "Another tool has put its own dinput8.dll into $sys. Remove that one first."
    fi
    proxy=$(built t150-dinput8.dll)
    cp "$builtin" "$sys/dinput8_orig.dll.new"
    cp "$proxy" "$sys/dinput8.dll.new"
    mv "$sys/dinput8_orig.dll.new" "$sys/dinput8_orig.dll"
    mv "$sys/dinput8.dll.new" "$sys/dinput8.dll"
    run_wine "$prefix" "$wine" reg add 'HKCU\Software\Wine\DllOverrides' /v dinput8 /t REG_SZ /d native,builtin /f ||
        die "Wine could not change its settings in $prefix."
    run_wine "$prefix" "$wine" reg add 'HKLM\System\CurrentControlSet\Services\WineBus' /v DisableHidraw /t REG_DWORD /d 1 /f || true
    say "Note: if the game does not see the wheel, add these two under Environment Variables in Heroic's settings for the game: SDL_JOYSTICK_HIDAPI = 0 and SDL_JOYSTICK_MFI = 0"
}

add_bottle() {
    local bottle=$1 script=third_party/crossover-wheel/install.sh proxy output
    [ -d bin ] && script=crossover-wheel/install.sh
    proxy=$(built t150-dinput8.dll)
    # Its closing words are about its own programs, so only show them if it fails.
    output=$(BOTTLE_ROOT="$(dirname "$bottle")" sh "$script" -b "${bottle##*/}" -d "$PWD/$proxy" --no-binaries 2>&1) ||
        die "$output"
    say "windows: set up in the bottle ${bottle##*/}"
}

remove_windows() { # KIND PATH
    local sys="$2/drive_c/windows/system32" wine
    is_proxy "$sys/dinput8.dll" || return 0
    if is_wines "$sys/dinput8_orig.dll"; then mv -f "$sys/dinput8_orig.dll" "$sys/dinput8.dll"; else rm -f "$sys/dinput8.dll"; fi
    if [ "$1" = prefix ]; then
        wine=$(heroic_prefixes | awk -F '\t' -v p="$2" '$3 == p { print $4; exit }')
        [ -z "$wine" ] || run_wine "$2" "$wine" reg delete 'HKCU\Software\Wine\DllOverrides' /v dinput8 /f || true
    else
        wine="$(crossover_root)/bin/wine"
        [ ! -x "$wine" ] || CX_BOTTLE_PATH="$(dirname "$2")" "$wine" --bottle "${2##*/}" --cx-app reg.exe delete \
            'HKCU\Software\Wine\DllOverrides' /v dinput8 /f >/dev/null 2>&1 || true
    fi
}

list_games() {
    local kind name path state
    { mac_games; crossover_bottles; heroic_prefixes; } | while IFS=$'\t' read -r kind name path _; do
        state=missing
        case $kind in
        ets2 | ats) if [ -f "$path/plugins/tmxffb.dylib" ]; then state=installed; fi ;;
        *) if is_proxy "$path/drive_c/windows/system32/dinput8.dll"; then state=installed; fi ;;
        esac
        printf '%s\t%s\t%s\t%s\n' "$kind" "$name" "$path" "$state"
    done
    if job_runs $switch_job; then printf 'agent\trunning\n'; fi
    if job_runs $service_job; then printf 'service\trunning\n'; fi
}

add_game() {
    case $1 in
    ets2 | ats) add_plugin "$2"; set_controls ;;
    crossover) add_bottle "$2"; start_service ;;
    prefix) add_prefix "$2"; start_service ;;
    *) die "Unknown kind: $1" ;;
    esac
}

remove_game() {
    case $1 in
    ets2 | ats) remove_plugin "$2" ;;
    crossover | prefix) remove_windows "$1" "$2" ;;
    *) die "Unknown kind: $1" ;;
    esac
}

# ---- Background programs

job_runs() { launchctl print "$domain/$1" >/dev/null 2>&1; }

stop_job() {
    launchctl bootout "$domain/$1" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        job_runs "$1" || break
        sleep 0.5
    done
    rm -f "$agents/$1.plist"
}

start_job() { # JOB LOG PROGRAM ARGUMENTS
    local job=$1 log=$logs/$2 program=$3 a file
    shift 3
    file=$(built "$program")
    stop_job "$job"
    mkdir -p "$home_dir" "$agents" "$logs"
    cp "$file" "$home_dir/$program.new"
    mv "$home_dir/$program.new" "$home_dir/$program"
    {
        say '<?xml version="1.0" encoding="UTF-8"?>'
        say '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        say '<plist version="1.0"><dict>'
        say "<key>Label</key><string>$job</string><key>ProgramArguments</key><array>"
        for a in "$home_dir/$program" "$@"; do say "<string>$a</string>"; done
        say '</array><key>RunAtLoad</key><true/><key>ProcessType</key><string>Interactive</string>'
        say '<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>'
        say "<key>StandardOutPath</key><string>$log</string><key>StandardErrorPath</key><string>$log</string>"
        say '</dict></plist>'
    } > "$agents/$job.plist"
    launchctl bootstrap "$domain" "$agents/$job.plist"
}

start_agent() {
    start_job $switch_job tmx-switch.log tmx-switch --watch --confirm
    say "agent: running, log in $logs/tmx-switch.log"
}

start_service() {
    mkdir -p "$home_dir"
    # Windows games can ask for the whole motor. Half of it until somebody chooses otherwise.
    [ -f "$home_dir/windows.conf" ] || say "-s 5000" > "$home_dir/windows.conf"
    start_job $service_job tmx-ffb.log crossover-wheeld -v -w -c "$home_dir/windows.conf"
    say "service: running, log in $logs/tmx-ffb.log"
}

# ---- Everything together

install_all() {
    local kind path found=
    while IFS=$'\t' read -r kind _ path; do
        [ -n "$kind" ] || continue
        found=1
        add_plugin "$path"
    done <<<"$(mac_games)"
    if [ -n "$found" ]; then set_controls; else say "plugin: ETS2 and ATS not found, skipped"; fi
    start_agent
    say ""
    say "Done. Quit Steam, plug in the wheel, and keep your hands off it for 15 seconds: it may spin."
}

show_status() {
    local kind name path state f
    if job_runs $switch_job; then say "agent: running"; else say "agent: not running"; fi
    if job_runs $service_job; then say "service: running"; else say "service: not running"; fi
    while IFS=$'\t' read -r kind name path state; do
        if [ -n "$path" ]; then say "$kind: $name, $state"; fi
    done <<<"$(list_games)"
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        case "$(get_constant "$f" c_relatsteer)" in
        0*) say "controls: wheel steering in $f" ;;
        *) say "controls: GAMEPAD steering in $f, run: ./install.sh controls" ;;
        esac
    done <<<"$(profiles)"
    if [ -x "$home_dir/tmx-switch" ]; then "$home_dir/tmx-switch" | grep -E '^(Wheel|Already|Refusing|Ready)' || true; fi
}

uninstall() {
    local kind path state
    need_game_closed
    while IFS=$'\t' read -r kind _ path state; do
        if [ "$state" = installed ]; then remove_game "$kind" "$path"; fi
    done <<<"$(list_games)"
    restore_controls
    stop_job $switch_job
    stop_job $service_job
    rm -f "$home_dir/tmx-switch" "$home_dir/crossover-wheeld"
    say "Removed. Your settings are still in $home_dir"
}

install_app() {
    [ ! -d bin ] || die "This is the app already."
    make app
    mkdir -p "$HOME/Applications"
    rm -rf "$HOME/Applications/TMX Control Panel.app"
    cp -R "build/TMX Control Panel.app" "$HOME/Applications/"
    say "app: $HOME/Applications/TMX Control Panel.app"
}

case "${1:-all}" in
all) install_all ;;
app) install_app ;;
games) list_games ;;
add | remove)
    [ $# -eq 3 ] || { say "$usage"; exit 2; }
    "$1_game" "$2" "$3"
    ;;
controls) set_controls ;;
agent) start_agent ;;
agent-off) stop_job $switch_job ;;
service) start_service ;;
service-off) stop_job $service_job ;;
status) show_status | sed -E -e "s#$HOME#~#g" -e 's#profiles/[^/]+/#profiles/.../#g' ;; # safe to post in a bug report
uninstall) uninstall ;;
-h | --help) say "$usage" ;;
*)
    say "$usage"
    exit 2
    ;;
esac
