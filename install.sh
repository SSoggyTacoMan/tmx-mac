#!/bin/bash
# Builds and installs the TMX driver for the current user. No root, no SIP changes, no system extension.
set -eu
cd "$(dirname "$0")"

usage='usage: ./install.sh [all|agent|plugin|controls|status|uninstall]

  all         everything below, the default
  agent       switches the wheel to joystick mode whenever it is plugged in
  plugin      input and force feedback for ETS2 and ATS
  controls    sets the games'"'"' profiles to wheel steering
  status      shows what is installed and whether the wheel is found
  uninstall   removes everything, keeps your force feedback settings'

name=local.tmx-switch
domain="gui/$(id -u)"
support="$HOME/Library/Application Support"
home_dir="$support/tmxffb"
plist="$HOME/Library/LaunchAgents/$name.plist"
log="$HOME/Library/Logs/tmx-switch.log"
constants="c_relatsteer c_rsteersens c_asteersens"

# Prints the program folder of every installed copy of the games, in all Steam libraries.
game_folders() {
    local library game
    { echo "$support/Steam"; sed -nE 's/^[[:space:]]*"path"[[:space:]]+"(.*)"/\1/p' \
        "$support/Steam/steamapps/libraryfolders.vdf" 2>/dev/null; } | sort -u | while IFS= read -r library; do
        for game in "Euro Truck Simulator 2" "American Truck Simulator"; do
            if [ -d "$library/steamapps/common/$game/$game.app/Contents/MacOS" ]; then
                echo "$library/steamapps/common/$game/$game.app/Contents/MacOS"
            fi
        done
    done
}

profiles() {
    local f
    for f in "$support/Euro Truck Simulator 2"/*profiles/*/controls_osx.sii \
             "$support/American Truck Simulator"/*profiles/*/controls_osx.sii; do
        if [ -f "$f" ]; then echo "$f"; fi
    done
}

get_constant() { sed -nE "s/.*constant $2 ([0-9.]+).*/\\1/p" "$1"; }
set_constant() { sed -E -i '' "s/(constant $2) [0-9.]+/\\1 $3/" "$1"; }

need_compiler() {
    xcode-select -p >/dev/null 2>&1 || { echo "Run this first, then try again: xcode-select --install"; exit 1; }
}

need_game_closed() {
    if pgrep -xq eurotrucks2 || pgrep -xq amtrucks; then echo "Quit the game first."; exit 1; fi
}

stop_agent() {
    launchctl bootout "$domain/$name" 2>/dev/null || return 0
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        launchctl print "$domain/$name" >/dev/null 2>&1 || return 0
        sleep 0.5
    done
}

install_plugin() {
    need_compiler
    need_game_closed
    make -s build/tmxffb.dylib
    local dir found=
    while IFS= read -r dir; do
        [ -n "$dir" ] || continue
        found=1
        if ! mkdir -p "$dir/plugins" || ! cp build/tmxffb.dylib "$dir/plugins/tmxffb.dylib.new"; then
            echo "macOS blocked this. Allow your terminal in System Settings > Privacy & Security > App Management."
            exit 1
        fi
        mv "$dir/plugins/tmxffb.dylib.new" "$dir/plugins/tmxffb.dylib"
        echo "plugin: installed in $dir/plugins"
    done <<<"$(game_folders)"
    [ -n "$found" ] || echo "plugin: ETS2 and ATS not found, skipped"
}

install_controls() {
    need_game_closed
    local f found=
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        found=1
        [ -f "$f.before-tmx" ] || cp -p "$f" "$f.before-tmx"
        set_constant "$f" c_relatsteer 0.000000 # the truck follows the wheel's position, not its speed
        set_constant "$f" c_rsteersens 1.000000 # no delay
        set_constant "$f" c_asteersens 6.000000
        echo "controls: wheel steering set in $f"
    done <<<"$(profiles)"
    [ -n "$found" ] || echo "controls: no game profile yet. Start the game once, then run: ./install.sh controls"
}

install_agent() {
    need_compiler
    make -s build/tmx-switch
    stop_agent
    mkdir -p "$home_dir" "$(dirname "$plist")" "$(dirname "$log")"
    cp build/tmx-switch "$home_dir/tmx-switch.new"
    mv "$home_dir/tmx-switch.new" "$home_dir/tmx-switch"
    cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$name</string>
    <key>ProgramArguments</key>
    <array><string>$home_dir/tmx-switch</string><string>--watch</string><string>--confirm</string></array>
    <key>RunAtLoad</key><true/>
    <key>StandardOutPath</key><string>$log</string>
    <key>StandardErrorPath</key><string>$log</string>
</dict>
</plist>
PLIST
    launchctl bootstrap "$domain" "$plist"
    echo "agent: running, log in $log"
}

show_status() {
    local dir f
    if launchctl print "$domain/$name" >/dev/null 2>&1; then echo "agent: running"; else echo "agent: not running"; fi
    while IFS= read -r dir; do
        [ -n "$dir" ] || continue
        if [ -f "$dir/plugins/tmxffb.dylib" ]; then echo "plugin: installed in $dir"; else echo "plugin: MISSING in $dir"; fi
    done <<<"$(game_folders)"
    while IFS= read -r f; do
        [ -n "$f" ] || continue
        case "$(get_constant "$f" c_relatsteer)" in
        0*) echo "controls: wheel steering in $f" ;;
        *) echo "controls: GAMEPAD steering in $f, run: ./install.sh controls" ;;
        esac
    done <<<"$(profiles)"
    if [ -x "$home_dir/tmx-switch" ]; then "$home_dir/tmx-switch" | grep -E '^(Wheel|Already|Refusing|Ready)' || true; fi
}

uninstall() {
    need_game_closed
    stop_agent
    rm -f "$plist" "$home_dir/tmx-switch"
    local dir f c
    while IFS= read -r dir; do
        [ -n "$dir" ] || continue
        rm -f "$dir/plugins/tmxffb.dylib"
        rmdir "$dir/plugins" 2>/dev/null || true
    done <<<"$(game_folders)"
    while IFS= read -r f; do
        if [ -z "$f" ] || [ ! -f "$f.before-tmx" ]; then continue; fi
        for c in $constants; do set_constant "$f" "$c" "$(get_constant "$f.before-tmx" "$c")"; done
        rm -f "$f.before-tmx"
    done <<<"$(profiles)"
    echo "Removed. Your force feedback settings are still in $home_dir/settings.ini"
}

case "${1:-all}" in
all)
    install_plugin
    install_controls
    install_agent
    echo
    echo "Done. Quit Steam, plug in the wheel, and keep your hands off it for 15 seconds: it may spin."
    ;;
plugin) install_plugin ;;
controls) install_controls ;;
agent) install_agent ;;
status) show_status | sed -E -e "s#$HOME#~#g" -e 's#profiles/[^/]+/#profiles/.../#g' ;; # safe to post in a bug report
uninstall) uninstall ;;
-h | --help) echo "$usage" ;;
*)
    echo "$usage"
    exit 2
    ;;
esac
