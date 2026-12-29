# ETS2 plugin

One file, `tmxffb.dylib`, with two halves:

- **Input:** gives the game steering, gas, brake and the buttons. No setup in the game's menu.
- **Force feedback:** reads the game's telemetry, computes forces and sends them to the wheel.

Install it from the game's page in the control panel, or with `./install.sh`. The game asks about "advanced SDK features" on every start: press OK, otherwise the plugin does not run. A game update may remove the file; install it again then.

## Why it has its own input half

ETS2 sees the wheel as a joystick, but names it by a memory address (`hid-044f-b67f-0x7fe3c2b825d0`), because the wheel has no serial number in joystick mode. That address was different on the next start, so bindings made in the menu would get lost. The plugin registers as a "semantical" device instead, whose inputs go straight to the game's own actions.

The game also has a steering **mode**. In gamepad mode (`c_relatsteer 1` in `controls_osx.sii`) the wheel sets how fast the steering moves instead of where it is, which feels delayed and far too sensitive. (Diagnosed from the profile and SCS's own description. The fix has not been driven yet.) `./install.sh controls` sets wheel mode and the fastest reaction in every profile, and keeps the old file as `controls_osx.sii.before-tmx`. Changing the controller type in the game's menu can undo this; run it again then.

**Do not also bind the wheel in the game's menu**, or steering counts twice.

## Settings

`~/Library/Application Support/tmxffb/settings.ini`, created on the first start. Forces can be changed while driving. Buttons need a restart of the game. Delete the file to get the defaults back.

- `steering_softness`: the wheel turns 900 degrees and full lock is always full lock. 0, the default, makes the truck follow exactly, 0.5 halves the reaction around the centre. Changes apply at once.
- `rotation`: how far the wheel turns, 270 to 900 degrees. Trucks feel right at 900.
- `wheel_centre`, `gas_released`, `gas_pressed`, `brake_released`, `brake_pressed`: written by the calibration in the control panel. The motor's own centre does not move with `wheel_centre`.
- `log_every`: seconds between the log lines. `wheel` is the real position, `sent` what the plugin told the game, `game` what the game made of it. `game` counts left as positive, so it should be `sent` with the opposite sign.

| Control | Default action |
|---|---|
| left / right paddle | gear down / up |
| A, B, X, Y | activate, engine, lights, parking brake |
| d-pad up, right, down, left | camera, right blinker, cruise control, left blinker |

Other names: every `semantical.NAME` in the game's `controls_osx.sii` can be used.

## Forces

| Force | From | Behaviour |
|---|---|---|
| spring | speed | light when standing still, firmer with speed |
| damper | speed | heavy when parking, light on the road |
| push, cornering | sideways acceleration | back towards straight ahead |
| push, bumps | front suspension, left against right | short tug towards the wheel that was hit |

The strengths are first guesses, not tuned by driving yet. On this wheel a push below about 18% does not move the rim at all, because of its own friction, so small bumps may not be felt.

## Safety

- Hard limits that settings cannot raise: 60% spring, 60% damper, 30% push.
- Every packet is checked against an allow list right before it is sent (`tmx_packet_allowed`).
- Paused: zero. Game hangs: zero after 0.25 s. Game crashes: the wheel ends the forces itself within a second, because every effect is only ever started for one second.
- Wheel unplugged while driving: the game sees released pedals and centred steering.

## Parts

| File | Job |
|---|---|
| `src/telemetry/plugin.cpp` | telemetry half |
| `src/telemetry/input.cpp` | input half |
| `src/ffb/ffb_model.c` | telemetry in, forces out |
| `src/ffb/ffb_gate.c` | limits, and zero when updates stop |
| `src/ffb/wheel_output.c` | the thread that reads and writes the wheel |
| `src/ffb/tmx_wheel.c` | the packets, and the allow list |
| `src/ffb/tmx_hid.c` | the only code that touches the device |

## Checking it

```bash
grep tmxffb "$HOME/Library/Application Support/Euro Truck Simulator 2/game.log.txt"
```

Expect `loaded`, `input ready`, `wheel connected`, then a line every second while driving. If `force` stays at 0 in turns, or `steering` and `lateral` have the same sign, the cornering direction needs a fix in `store_x`.
