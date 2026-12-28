# Mac-only probe findings (2026-12-21)

Raw dumps are in `../captures/`. Everything below was observed on this Mac (MacBook Air M2, macOS 27.4) with Steam quit and the wheel plugged in with its power adapter. Nothing was sent to the wheel.

## Wheel as seen by macOS
- `Thrustmaster TMX GIP Racing Wheel`, VID `0x044F`, PID `0xB67E`, vendor class 255/255/255, full speed.
- No HID device, no Apple driver bound. With Steam quit the `UsbExclusiveOwner` lock disappeared (`captures/ioreg_usb_nosteam.txt`).
- `GCController.controllers()` = 0 and `GCRacingWheel.connectedRacingWheels` = 0 over 4 seconds (script: a short Swift check using GameController, run with Steam quit). So macOS's built-in Xbox/wheel support does not claim this device.
- The PID and class did not change for two 5-minute watcher runs (`captures/mode_watch.log`, `captures/mode_watch2.log`).

## Indicators and the MODE button (from the official TMX manual)
- MODE button + red/green light: swaps gas and clutch pedals for 3-pedal sets. With the 2-pedal set the light must stay red. It is not a USB/protocol mode switch.
- A second light, white, sits with the Xbox Guide button. The manual labels it "Xbox Guide button + White indicator light". On this wheel the MODE light is red and the white light is on.
- Manual's PC setup: install Thrustmaster's driver and force-feedback software.

## ETS2 on macOS (Steam build)
- Binary: `eurotrucks2` is **x86_64 only** (runs under Rosetta). Any plugin we load into it must be x86_64.
- Linked frameworks: IOKit, Steam API (`libsteam_api.dylib`), AppKit/Metal/OpenGL, FMOD. **No GameController, no SDL, no ForceFeedback framework.**
- Game log shows `[hid] Detected HID device ...` lines: ETS2 enumerates **HID devices itself through IOKit**. The TMX is not an HID device here, so ETS2 cannot see it directly.
- Steam Input: the binary contains Steam Input mode settings (simple/advanced) and a `steam_input_device` type, so ETS2 can take controllers through Steam Input. Whether Steam Input exposes this GIP wheel to ETS2 is **untested**.
- Telemetry: the binary contains a `%s/plugins` path and telemetry-API init/version messages, so the Mac build appears to **load telemetry plugins** (telemetry-driven force feedback looks viable). Untested: exact plugin directory and file naming on macOS.
- FFB: the game has a full set of force-feedback options (gain, bumps, centering, engine, collisions, and more) in its code. Whether the Mac build actually sends FFB to a device is unknown.

## Implications
1. ETS2 will not see the wheel through its own HID path. It must come via Steam Input, or via a bridge we build.
2. Telemetry-driven FFB remains the most promising FFB route without a virtual device.
3. Next Mac-only tests: Steam Input with the wheel in ETS2 (user test), then a listen-only GIP logger.

## Later findings (2026-12-25)
This page is the record of the first pass. Since then: the wheel turned out to have a HID joystick mode it can be switched into, the plugin folder and naming are known, and the ETS2 binary was found to have no way to send force feedback itself. See `research.md`.
