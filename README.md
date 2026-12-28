# tmx-mac

[![test](https://github.com/SSoggyTacoMan/tmx-mac/actions/workflows/test.yml/badge.svg)](https://github.com/SSoggyTacoMan/tmx-mac/actions/workflows/test.yml)

Use a **Thrustmaster TMX** racing wheel on a Mac, with force feedback in Euro Truck Simulator 2.

Thrustmaster has no Mac driver for the TMX, and macOS doesn't see it as a controller when you plug it in. This project fixes both. It needs no kernel or system extension, no SIP changes, no admin password and no paid developer account.

> **Early version.** Tested with one TMX, on one Mac (MacBook Air M2, macOS 27.4).

## What works

| | Status |
|---|---|
| Wheel, pedals, paddles, A/B/X/Y, d-pad | Tested |
| Force feedback motor: centring, damping, push | Tested |
| Pedals in ETS2 | Tested |
| Steering in ETS2 | First drive felt delayed and too sensitive. A fix is included, but not driven yet |
| Force feedback in ETS2 | Tested with a simulated drive. Strength not tuned by driving yet |
| Automatic setup on plug-in | Included, not tried with a real plug-in yet |
| American Truck Simulator | Should work with the same plugin, not tested |

### Other games

| Game | Steering and pedals | Force feedback |
|---|---|---|
| ETS2, ATS | Yes, through the plugin | Yes, through the plugin |
| Mac games that support any USB joystick | Should work, not tested. Set the wheel up in the game's controls menu | No |
| Mac games that only support Xbox or PlayStation controllers | No | No |
| Windows games in CrossOver | Not tested | No |

Force feedback needs code for each game, because macOS has no force feedback driver for this wheel. ETS2 and ATS work because they share live driving data with plugins.

## Install

You need a Mac, the wheel **with its power adapter**, and Apple's command line tools. If you don't have those tools yet, run `xcode-select --install` first.

1. Quit the game and Steam.
2. In Terminal, run:

   ```bash
   git clone https://github.com/SSoggyTacoMan/tmx-mac.git
   cd tmx-mac
   ./install.sh
   ```

3. Put the wheel on a stable surface and plug in its power adapter and USB cable. **Keep your hands off for 15 seconds, because it may spin by itself.**
4. Open the game, choose your profile, and press **OK** on the message about advanced SDK features. It appears on every start.

Don't set up the wheel in the game's menu. The plugin already does that, and doing both makes steering count twice.

From then on, plug the wheel in **before** you open Steam. Steam takes over the wheel otherwise, and it can't be switched.

To check what is installed, run `./install.sh status`. To remove everything, run `./install.sh uninstall`.

## Buttons and force strength

Both are in this file, created the first time you start the game:

```
~/Library/Application Support/tmxffb/settings.ini
```

- `strength` scales all forces, from `0` (off) to `1`. Force changes apply within a second, even while driving.
- `steering_softness` makes the steering calmer around the centre, from `0` to `1`.
- Button changes need a restart of the game.

| Control | Default |
|---|---|
| Left / right paddle | Gear down / up |
| A | Activate |
| B | Engine |
| X | Lights |
| Y | Parking brake |
| D-pad up / down | Camera / cruise control |
| D-pad left / right | Blinkers |

All settings are explained in [docs/ets2_plugin.md](docs/ets2_plugin.md).

## If something is wrong

| Problem | Try this |
|---|---|
| The wheel does nothing | Quit Steam, unplug the wheel, wait 5 seconds and plug it back in. Then look at `~/Library/Logs/tmx-switch.log` |
| The wheel is very stiff | Normal until the game starts. To loosen it now: `make && build/tmx-ffb release --confirm` |
| Steering is delayed or far too sensitive | Quit the game and run `./install.sh controls`. Changing the controller type in the game can undo this |
| It stopped working after a game update | Run `./install.sh plugin` again |
| "Operation not permitted" during install | Allow your terminal in System Settings > Privacy & Security > App Management |
| The wheel does something odd | Unplug it. That always stops it |

To see what the wheel sends, run `make && build/tmx-watch`.

## Safety

The wheel has a real motor, so:

- Forces are limited in the code: at most 60% for centring and damping, and 30% for pushes. Settings can't raise that.
- Every packet is checked against a short list of allowed ones before it is sent. Firmware is never touched.
- Forces stop when you pause, after 0.25 seconds if the game hangs, and within about a second if it crashes.

Still, keep fingers and children away from the spokes while it is switching or being tested. You use this at your own risk.

## How it works

1. The TMX starts in an Xbox mode that macOS can't use. `tmx-switch` sends the two small USB commands that turn it into a normal USB joystick. Unplugging the wheel undoes this.
2. The plugin, `tmxffb.dylib`, reads the wheel and gives steering, pedals and buttons to the game.
3. The same plugin reads speed, cornering and suspension from the game, turns them into forces, and sends those to the wheel.

| Read more | |
|---|---|
| [docs/tools.md](docs/tools.md) | The command line tools |
| [docs/ets2_plugin.md](docs/ets2_plugin.md) | The plugin and its settings |
| [docs/protocol.md](docs/protocol.md) | What the wheel sends and accepts, with proof |
| [docs/research.md](docs/research.md) | Background and sources |

## Development

```bash
make        # build everything into build/
make test   # run all tests, no wheel needed, nothing is sent to one
```

Reports from other TMX wheels, Macs and games are very welcome. Please include the output of `./install.sh status` and your macOS version.

## Credits

The TMX's commands were worked out from the published work of others, mainly [TMX-driver](https://github.com/emtek995/TMX-driver), [hid-tmx](https://github.com/PhrolovaMoe/hid-tmx), [t150_driver](https://github.com/scarburato/t150_driver) and [crossover-wheel](https://github.com/renaudallard/crossover-wheel). The code here is original. All sources are listed in [docs/research.md](docs/research.md#8-sources).

[MIT licence](LICENSE). The SCS SDK headers in `third_party/` are © SCS Software, under [their own MIT-style licence](third_party/scs_sdk_1_17/sdk_license.txt).

Not affiliated with Thrustmaster or SCS Software.
