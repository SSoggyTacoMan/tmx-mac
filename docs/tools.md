# Tools: how to build, test and run them

The switch, the live viewer, the motor test and the plugin have all been run on the real wheel (2026-12-28).

## Build and test

```bash
make        # builds into build/
make test   # runs every test, sends nothing to any device
```

Needs only the Xcode Command Line Tools. `make` installs nothing.

| Program | What it does | Can it write to USB? |
|---|---|---|
| `build/tmx-switch` | switches the wheel to joystick mode | only with `--confirm`, and only the three known requests |
| `build/tmx-watch` | shows and records what the wheel sends | no |
| `build/tmx-ffb` | loosens the wheel, stops all forces, or measures the motor | only with `--confirm`, and only packets on the allow list |
| `build/tmxffb.dylib` | ETS2 and ATS plugin, see `ets2_plugin.md` | yes, same allow list |
| `build/TMX Control Panel.app` | the control panel, `make app` | yes, same allow list |
| `build/crossover-wheeld` | background program for Windows games | yes, what the game asks for |
| `build/t150-dinput8.dll` | goes into a Windows game's folder, `make dll` | no, it talks to `crossover-wheeld` |
| `build/usb_descriptors` | prints the wheel's USB descriptors | no |
| `build/tmx-decode` | decodes joystick-mode reports from text | no, it only reads text |
| `build/drive_sim` | plays a 20 second drive to the real plugin. Build with `make build/drive_sim` | yes, **moves the wheel** |

`make app` and `make dll` need mingw: `brew install mingw-w64`.

## Install and remove

```bash
./install.sh                    # ETS2, ATS and the automatic switch
./install.sh app                # builds the control panel into ~/Applications
./install.sh games              # what can be set up: kind, name, folder, state
./install.sh add KIND FOLDER    # sets up one of them, also CrossOver bottles and Heroic games
./install.sh remove KIND FOLDER
./install.sh controls           # sets the games' profiles to wheel steering, see ets2_plugin.md
./install.sh status             # what is installed, and is the wheel found
./install.sh uninstall          # removes all of it, keeps your settings
```

The control panel does the same with this very script.

No admin rights, no SIP change, no system extension. The automatic switch is `~/Library/LaunchAgents/local.tmx-switch.plist`, its log is `~/Library/Logs/tmx-switch.log`. It waits 5 seconds before it switches, waits while Steam runs, and tries once per plug-in. So **plug the wheel in before opening Steam**, hands off.

## 1. USB descriptors

Plug in the wheel and its power adapter. Steam may stay open, because this never opens the device.

```bash
set -o noclobber   # never overwrite a capture
build/usb_descriptors > captures/usb_descriptors.txt
cat captures/usb_descriptors.txt
```

- Expected in power-on mode: `idProduct: 0xb67e`, interface `0xff/0x47/0xd0`, endpoints `0x01` OUT and `0x81` IN, interrupt, 64 bytes, interval 4.
- A line starting with `PROBLEM` means the descriptor does not add up. Keep the file and look into it.
- Then move the endpoints into the table in `protocol.md`. The serial number is left out of the output on purpose.
- `build/usb_descriptors --decode "09 02 ..."` decodes a descriptor given as hex, without a device.

## 2. Mode switch

**Read this first.** The rim may spin by itself. Keep hands, hair and cables away. Quit Steam completely. Connect the power adapter.

```bash
build/tmx-switch                      # dry run: shows the wheel, the bytes and what is missing
build/tmx-switch --confirm            # both steps, B67E -> B65D -> B67F
build/tmx-switch --confirm --step 1   # only the first step
build/tmx-switch --confirm --step 2   # only the second, to finish a switch that stopped half way
```

What it guarantees, each checked by a test:

- Without `--confirm` it sends nothing. An unknown option also sends nothing.
- It can only send `41 53 01 00 00 00 00 00` and `41 53 07 00 00 00 00 00`. There is no option for other bytes.
- It refuses if Steam is running, if another program holds the wheel, or if there is not exactly one wheel.
- It counts down 5 seconds first. Ctrl-C stops it before the next request.
- It never retries. If the wheel does not come back in the expected mode within 60 seconds, it stops.
- Step 2 only follows step 1 if the same wheel came back on the same USB port.
- It never opens or claims the wheel, so there is nothing left locked if it is killed.

`B65D` is also used by other Thrustmaster wheels. Use `--step 2` only if you know the wheel is the TMX.

| Exit code | Meaning |
|---|---|
| 0 | done, or dry run |
| 1 | refused, nothing sent |
| 2 | wrong options, nothing sent |
| 3 | something was attempted and the result is not as expected: unplug the wheel to start over |
| 130 | stopped with Ctrl-C |

`--watch` keeps running and switches each wheel that gets plugged in. This is what the agent uses.

## 3. Live viewer and motor test

```bash
build/tmx-watch                                   # live values, Ctrl-C ends it
build/tmx-watch --quiet --record captures/reports/NAME.txt
build/tmx-ffb release --confirm                   # wheel stiff outside the game? this loosens it
build/tmx-ffb stop --confirm                      # ends every force at once
build/tmx-ffb measure --confirm                   # about 25 s, THE RIM TURNS BY ITSELF, hands off
```

Without `--confirm`, `tmx-ffb` prints every packet it would send. If the wheel ever does something odd, unplug it: that always stops it.

## 4. Report decoder

```bash
build/tmx-decode "07 90 82 ff 03 ff 03 ff 03 00 00 00 00 00 0f"
```

It also reads one report per line from standard input. Add real reports from this wheel to `tests/fixtures/b67f_reports.txt`, marked `observed`, and update the count in `tests/test_report.c`.

## 5. Windows games

What a game sees can be checked without a game. In the folder of a game that is set up, with the background program running:

```bash
WINEPREFIX=FOLDER wine build/probe_dinput.exe      # lists the wheel, its axes and its forces
WINEPREFIX=FOLDER wine build/probe_dinput.exe -f   # MOVES THE WHEEL, plays two effects
tail -f ~/Library/Logs/tmx-ffb.log
```

Only one program sends forces at a time. The plugin and the control panel hold a lock on `~/Library/Application Support/tmxffb/wheel.lock` while they do, and `crossover-wheeld` lets go of the wheel until that lock is gone.
