# tmx-mac

[![test](https://github.com/SSoggyTacoMan/tmx-mac/actions/workflows/test.yml/badge.svg)](https://github.com/SSoggyTacoMan/tmx-mac/actions/workflows/test.yml)

Use a **Thrustmaster TMX** racing wheel on a Mac, with a control panel and force feedback.

Thrustmaster has no Mac driver for the TMX, and macOS doesn't see it as a controller when you plug it in. This project fixes both. It needs no kernel or system extension, no SIP changes, no admin password and no paid developer account.

<img src="docs/control-panel.png" width="720" alt="TMX Control Panel, showing the wheel turned to the right, the pedals, the buttons and the force feedback tests">

> **Early version.** Tested with one TMX, on one Mac (MacBook Air M2, macOS 27.4). See [what is tested](#what-is-tested).

## Which games work?

| Game | Steering, pedals, buttons | Force feedback |
|---|---|---|
| Euro Truck Simulator 2, American Truck Simulator | Yes, set up for you | Yes |
| Windows games in CrossOver or Heroic that use DirectInput | Should work, set them up in the game's menu | Should work |
| Other Windows games in CrossOver or Heroic | Depends on the game | No |
| Mac games that support any USB joystick | Should work, set them up in the game's menu | No |
| Mac games that only support Xbox or PlayStation controllers | No | No |
| Cloud gaming, such as GeForce NOW | Not checked | No |

macOS has no force feedback driver for this wheel, so games can't use it by themselves. ETS2 and ATS get a plugin. Windows games get a small add-on that passes their forces to the wheel.

## Install

1. Quit your games and Steam.
2. Download **TMX-Control-Panel.dmg** from the [releases page](https://github.com/SSoggyTacoMan/tmx-mac/releases), open it, and drag the app to Applications.
3. Open the app. macOS blocks it the first time, because it isn't signed with a paid developer account. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
4. On the **Games** page, turn on **Get the wheel ready when it is plugged in**, then click **Set up** next to your games.
5. Put the wheel on a stable surface and plug in its power adapter and USB cable. **Keep your hands off for 15 seconds, because it may spin by itself.**

From then on, plug the wheel in **before** you open Steam. Steam takes over the wheel otherwise, and it can't be switched.

**In ETS2 and ATS**, press **OK** on the message about advanced SDK features. It appears on every start. Don't set up the wheel in the game's menu, or steering counts twice.

**In Windows games**, choose the wheel in the game's controls menu, turn force feedback on, and set the same rotation as in the control panel.

<details>
<summary><b>Build it yourself instead</b></summary>

You need Apple's command line tools (`xcode-select --install`). Full Xcode is not needed.

```bash
git clone https://github.com/SSoggyTacoMan/tmx-mac.git
cd tmx-mac
./install.sh          # ETS2, ATS and the automatic switch, without the app
```

For the app and Windows games you also need mingw:

```bash
brew install mingw-w64
./install.sh app      # builds the app into ~/Applications
```

`./install.sh --help` lists everything else it can do.

</details>

## The control panel

- **Wheel:** shows the wheel, pedals and buttons live, and tests the motor.
- **Forces:** rotation from 270° to 900°, and how strong each force is. Changes work while you drive.
- **Buttons:** what each button does in ETS2 and ATS.
- **Games:** sets games up and takes them out again.
- **Help:** fixes for common problems, and removing everything.

## What is tested

| | Status |
|---|---|
| Wheel, pedals, paddles, A/B/X/Y, d-pad | Tested on the wheel |
| Force feedback motor: centring, weight, push | Tested on the wheel |
| Rotation setting | Tested on the wheel |
| Pedals in ETS2 | Tested in the game |
| Steering in ETS2 | First drive felt delayed and too sensitive. A fix is included, but not driven yet |
| Force feedback in ETS2 | Tested with a simulated drive. Strength not tuned by driving yet |
| American Truck Simulator | Not tried. It uses the same plugin as ETS2 |
| Automatic switch on plug-in | Not tried with a real plug-in yet |
| Control panel | Not tried with the wheel yet |
| Windows games | The add-on passes its tests in Wine 11 on a Mac. Not tried with a game or with the wheel yet |

The Windows part comes from [crossover-wheel](https://github.com/renaudallard/crossover-wheel), whose author reports working force feedback in Assetto Corsa with a Thrustmaster T150. The TMX uses the same commands.

Reports from other wheels, Macs and games are very welcome. Please include your macOS version and, if you built it yourself, the output of `./install.sh status`.

## If something is wrong

| Problem | Try this |
|---|---|
| The wheel does nothing | Quit Steam, unplug the wheel, wait 5 seconds and plug it back in |
| The wheel is very stiff | Normal until a game takes it. Click **Loosen wheel** in the control panel |
| ETS2 steering is delayed or too sensitive | Quit the game and click **Update** on the Games page |
| It stopped working after a game update | Click **Update** on the Games page |
| A Windows game has no force feedback | Check that **Force feedback for Windows games** is on before you start the game |
| Setting up a game is blocked | Allow the app in System Settings > Privacy & Security > App Management |
| The wheel does something odd | Unplug it. That always stops it |

Logs are in `~/Library/Logs/tmx-switch.log` and `~/Library/Logs/tmx-ffb.log`.

## Safety

The wheel has a real motor, so:

- In ETS2, ATS and the motor test, forces are limited to 60% for centring and weight, and 30% for pushes. Settings can't raise that, and every packet is checked against a short list of allowed ones.
- **Windows games can use the wheel's full strength**, as they do on Windows. Start with a low **Overall** setting.
- Forces stop within about a second when a game crashes. If a Windows game freezes without closing, its last force can stay on, so unplug the wheel.
- Firmware is never touched.

Keep fingers and children away from the spokes while the wheel is switching or being tested. You use this at your own risk.

## How it works

1. The TMX starts in an Xbox mode that macOS can't use. `tmx-switch` sends the two small USB commands that turn it into a normal USB joystick. Unplugging the wheel undoes this.
2. **ETS2 and ATS:** a plugin gives the game steering, pedals and buttons, and turns its speed, cornering and suspension data into forces.
3. **Windows games:** an add-on inside the game's Windows folder catches the forces the game sends and passes them to `crossover-wheeld`, a background program that sends them to the wheel.
4. Only one of these uses the motor at a time. They take turns by themselves.

| Read more | |
|---|---|
| [docs/tools.md](docs/tools.md) | The command line tools |
| [docs/ets2_plugin.md](docs/ets2_plugin.md) | The ETS2 and ATS plugin and its settings |
| [docs/protocol.md](docs/protocol.md) | What the wheel sends and accepts, with proof |
| [docs/research.md](docs/research.md) | Background and sources |

## Development

```bash
make        # build the tools and the plugin
make test   # run all tests, no wheel needed, nothing is sent to one
make app    # build the control panel, needs mingw-w64
```

## Credits

The Windows part is [crossover-wheel](https://github.com/renaudallard/crossover-wheel) by Renaud Allard (BSD 2-Clause), with the TMX added. What was changed is listed in [third_party/crossover-wheel/TMX-MAC.md](third_party/crossover-wheel/TMX-MAC.md).

The TMX's commands were worked out from the published work of others, mainly crossover-wheel, [TMX-driver](https://github.com/emtek995/TMX-driver), [hid-tmx](https://github.com/PhrolovaMoe/hid-tmx) and [t150_driver](https://github.com/scarburato/t150_driver). All sources are listed in [docs/research.md](docs/research.md#8-sources).

Everything outside `third_party/` is original and under the [MIT licence](LICENSE). The SCS SDK headers are © SCS Software, under [their own MIT-style licence](third_party/scs_sdk_1_17/sdk_license.txt).

Not affiliated with Thrustmaster or SCS Software.
