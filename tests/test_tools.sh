#!/bin/bash
# Checks the built programs from the outside, plus the safety promises made in docs/tools.md.
# tmx-switch and tmx-ffb are only ever run WITHOUT --confirm here.
cd "$(dirname "$0")/.." || exit 1
fail=0
ok() { if "${@:2}"; then n=$((n + 1)); else echo "failed: $1"; fail=1; fi; }
n=0
exits() { local want=$1; shift; "$@" >/dev/null 2>&1; [ $? -eq "$want" ]; }
prints() { local want=$1; shift; "$@" 2>&1 | grep -qF -- "$want"; }
absent_symbol() { ! nm "$2" | grep -q "$1"; }
absent() { ! grep -rnE "$1" "${@:2}"; }

good="09 02 09 00 00 01 00 80 32"
ok "decode good descriptor" exits 0 build/usb_descriptors --decode "$good"
ok "decode bad descriptor" exits 1 build/usb_descriptors --decode "$good 00 04"
ok "decode non-hex" exits 2 build/usb_descriptors --decode "hello"
ok "bad option" exits 2 build/usb_descriptors --bogus

ok "decode a report" prints "steering=33424" build/tmx-decode "07 90 82 ff 03 ff 03 ff 03 00 00 00 00 00 0f"
ok "report exit status" exits 1 build/tmx-decode "02 54"
ok "reports on stdin" bash -c 'printf "# note\n\n07 00 80 ff 03 ff 03 ff 03 00 00 05 00 00 02 # x\n" | build/tmx-decode | grep -qF "hat= 2 buttons=1 3"'

# What it says depends on the wheel being plugged in, but it must never send.
never_sends() { local text; text=$("$@") && ! grep -q Sending <<<"$text"; }
ok "switch dry run is the default" never_sends build/tmx-switch
ok "watch without confirm sends nothing" never_sends build/tmx-switch --watch
ok "force dry run is the default" prints "DRY RUN: nothing was sent." build/tmx-ffb measure
ok "force usage error" exits 2 build/tmx-ffb push
ok "usage error" exits 2 build/tmx-switch --value 9

# Two USB requests: the write of tmx_requests, and the question whether a wheel is a T150, which only reads (0xc1).
ok "one USB write in the whole source" [ "$(grep -rnE '\)->(DeviceRequest|ControlRequest)' src tools | wc -l)" -eq 2 ]
is_t150() { sed -n '/^static bool is_t150/,/^}/p' src/init/main.c; }
ok "the other USB request only reads" [ "$(is_t150 | grep -cE '\)->DeviceRequestTO|\.bmRequestType = 0xc1,|\.bRequest = 73,')" -eq 3 ]
ok "one HID write in the whole source" [ "$(grep -rn "IOHIDDeviceSetReport" src tools | wc -l)" -eq 1 ]
ok "no other way to write to a device" absent \
    'USBDeviceOpen|USBInterfaceOpen|WritePipe|IOHIDDeviceSetValue|SetConfiguration|ReEnumerate|libusb_' \
    src --include='*.c' --include='*.cpp' --include='*.h'

p=build/tmxffb.dylib
ok "plugin is x86_64 only" [ "$(lipo -archs $p)" = x86_64 ]
ok "plugin exports" [ "$(nm -gU $p | awk '{print $3}' | sort | xargs)" = "_scs_input_init _scs_input_shutdown _scs_telemetry_init _scs_telemetry_shutdown" ]
ok "plugin links system libraries only" [ -z "$(otool -L $p | tail -n +2 | grep -vE 'tmxffb.dylib|/usr/lib/lib(System.B|c\+\+.1).dylib|/System/Library/Frameworks/')" ]
ok "shipped plugin has no fake wheel" absent_symbol fake_get $p
ok "plugin is signed" codesign --verify $p

printf '%-12s %d checks, %s\n' tools $n "$([ $fail -eq 0 ] && echo '0 failed' || echo FAILED)"
exit $fail
