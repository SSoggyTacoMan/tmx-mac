<div align="center">

<img src="docs/pictures/icon.png" width="128" alt="">

# TMX Control Panel for Mac

**Your Thrustmaster TMX, finally working on macOS. With force feedback.**

[![Tests](https://github.com/SSoggyTacoMan/tmx-mac/actions/workflows/test.yml/badge.svg)](https://github.com/SSoggyTacoMan/tmx-mac/actions/workflows/test.yml)
[![Security](https://github.com/SSoggyTacoMan/tmx-mac/actions/workflows/codeql.yml/badge.svg)](https://github.com/SSoggyTacoMan/tmx-mac/actions/workflows/codeql.yml)
[![Release](https://img.shields.io/github/v/release/SSoggyTacoMan/tmx-mac?include_prereleases&label=download&color=ff7329)](https://github.com/SSoggyTacoMan/tmx-mac/releases)
![macOS 13 or newer](https://img.shields.io/badge/macOS-13%2B-black?logo=apple)
[![MIT](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)

[**Download**](https://github.com/SSoggyTacoMan/tmx-mac/releases) · [Games](#games) · [Install](#install) · [Problems?](#something-wrong)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pictures/wheel-dark.jpg">
  <img src="docs/pictures/wheel.jpg" width="880" alt="The app's main window. A 3D model of the wheel follows the real one, with the game, pedals and pressed buttons beside it.">
</picture>

</div>

Thrustmaster has no Mac driver for the TMX, and macOS ignores the wheel when you plug it in. This app wakes it up, sets up your games, and drives the motor.

No kernel extension, no SIP changes, no admin password.

> [!NOTE]
> **Early version.** Built and tested with one TMX on one Mac (MacBook Air M2, macOS 27.4). [See what has been tested](#what-has-been-tested) before you count on it.

## What it does

- **Force feedback** in Euro Truck Simulator 2, American Truck Simulator and Windows games that use DirectInput.
- **A game library with cover art.** It finds your Steam games, and knows about 55 driving games and how the wheel works in each.
- **Settings per game.** Rotation and strength change by themselves when a Steam game starts.
- **Keyboard mode.** The wheel presses keys, so you can use it in games that don't know wheels, even Roblox or GeForce NOW.
- **Centring for games without force feedback,** so the wheel doesn't feel dead.
- **A setup assistant** for the first start, one step at a time.
- **Calibration** of the centre, the pedals and the buttons. It works in this app, in keyboard mode, and in ETS2 and ATS. Other games have their own.
- **A live 3D view** of the wheel and its pedals, and tests for the motor. Light and reflections follow your pointer.
- **A menu bar panel** with a live wheel. Pause the forces, change strength and rotation, or start a game without leaving what you're doing.

<div align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pictures/games-dark.jpg">
  <img src="docs/pictures/games.jpg" width="435" alt="The game library with cover art">
</picture>
<img src="docs/pictures/game-ets2.jpg" width="435" alt="The page of Euro Truck Simulator 2">
<img src="docs/pictures/game-windows.jpg" width="435" alt="The page of a Windows game, in dark mode">
<img src="docs/pictures/forces.jpg" width="435" alt="Force feedback settings">
<img src="docs/pictures/setup.jpg" width="435" alt="The first page of the setup assistant">
<img src="docs/pictures/calibration.jpg" width="435" alt="Calibration, asking for the accelerator, which is lit in blue on the 3D pedals">
<br><br>
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pictures/menu-bar-dark.png">
  <img src="docs/pictures/menu-bar.png" width="320" alt="The menu bar panel: the wheel, the game, switches for forces and keyboard mode, strength and rotation">
</picture>
</div>

## Games

| | Steering, pedals, buttons | Force feedback |
|---|---|---|
| **Euro Truck Simulator 2, American Truck Simulator** | Automatic | ✅ Full |
| **Windows games** in CrossOver or Heroic, if they use DirectInput<br><sub>BeamNG.drive, DiRT Rally 2.0, Automobilista 2, Wreckfest, RaceRoom and others</sub> | Choose the wheel in the game | ✅ From the game |
| **Mac games that support wheels or joysticks**<br><sub>DiRT Rally, GRID Autosport, F1 2017, SnowRunner and others</sub> | Choose the wheel in the game | Centring only |
| **Any other game** you can play with a keyboard | Keyboard mode | Centring only |

Which games support wheels comes from [PCGamingWiki](https://www.pcgamingwiki.com). Most of them have **not** been tried with this app yet. If you try one, [tell me how it went](https://github.com/SSoggyTacoMan/tmx-mac/issues/new?template=game.yml).

Some online games don't run in CrossOver or Heroic because of their anti-cheat.

## Install

1. **Download** `TMX-Control-Panel.dmg` from the [releases page](https://github.com/SSoggyTacoMan/tmx-mac/releases). Open it and drag the app to Applications.
2. **Open the app.** macOS blocks it the first time, because it isn't signed with a paid developer account. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
3. **Follow the setup assistant.** When you plug in the wheel, keep your hands off for 15 seconds. It may spin by itself.

> [!IMPORTANT]
> Plug the wheel in **before** you open Steam. Steam blocks the wheel while it's asleep.

<details>
<summary><b>Build it yourself</b></summary>

<br>

You need Apple's command line tools (`xcode-select --install`) and mingw. Full Xcode is not needed.

```bash
brew install mingw-w64
git clone https://github.com/SSoggyTacoMan/tmx-mac.git
cd tmx-mac
./install.sh app      # builds the app into ~/Applications
```

`./install.sh --help` lists what works without the app.

</details>

## Something wrong?

| | |
|---|---|
| **The wheel does nothing** | Quit Steam, unplug the wheel, wait 5 seconds and plug it back in. |
| **The wheel is stiff** | Normal until a game takes it. Choose **Motor > Loosen Wheel**. |
| **The centre or the pedals are off** | Open **Wheel** and click **Calibrate**. |
| **ETS2 ignores the wheel** | Click **OK** when it asks about SDK features. It asks on every start. |
| **ETS2 steers late or too much** | Quit the game, open its page in the app and click **Repair**. Don't set up the wheel in the game's own menu. |
| **It stopped after a game update** | Click **Repair** on the game's page. |
| **A Windows game has no forces** | Set up its bottle on the game's page, turn on force feedback in the game, and restart it. |
| **Keyboard mode does nothing** | Allow the app in System Settings > Privacy & Security > Accessibility. |
| **Something feels wrong** | Unplug the wheel. That always stops it. |

Still stuck? Open **Settings > About**, click **Copy Report**, and [open an issue](https://github.com/SSoggyTacoMan/tmx-mac/issues/new/choose).

## Thrustmaster T150

The T150 speaks the same language as the TMX, so this app supports it too, up to 1080°. **Nobody has tried that yet**, because I have no T150. What it's based on:

- [crossover-wheel](https://github.com/renaudallard/crossover-wheel) measured the wake-up command, the reports and the forces on a real T150, on a Mac.
- Its wake-up command is only sent after the wheel has answered that it is a T150.
- Set the switch on the wheel's base to **PS3**.
- The button names come from the official manual, and the 3D model was traced from Thrustmaster's product photo. Its pedals are the same as the TMX's.

<img src="docs/pictures/wheel-t150.jpg" width="880" alt="The app's main window with a Thrustmaster T150, with its blue grips and PlayStation buttons">

If you have one, please [tell me how it goes](https://github.com/SSoggyTacoMan/tmx-mac/issues/new?template=problem.yml).

## Safety

The wheel has a real motor. Keep fingers, hair and children away from the spokes while it wakes up or is being tested.

- In ETS2, ATS, centring and motor tests, forces are limited in the code to 60% for centring and weight, and 30% for pushes.
- **Windows games can use the whole motor,** so they start at half. You can change that under Force Feedback.
- When a game crashes, its forces stop within about a second. If a Windows game freezes without closing, the last force can stay, so unplug the wheel.
- The wheel's firmware is never touched.

You use this at your own risk.

## What has been tested

| | |
|---|---|
| Wheel, pedals, paddles, A/B/X/Y, d-pad, rotation | ✅ On the wheel |
| Motor: centring, weight, pushes | ✅ On the wheel |
| ETS2, pedals | ✅ In the game |
| ETS2, steering | ⚠️ The first drive felt late and too sensitive. A fix is in, but not driven yet |
| ETS2, forces | ⚠️ With a simulated drive on the wheel. Not tuned on the road yet |
| Waking up by itself when plugged in | ⚠️ Not yet with the wheel |
| The app: setup assistant, calibration, motor tests, centring, keyboard mode | ⚠️ Automatic tests only, not yet with the wheel |
| Windows games | ⚠️ Automatic tests on Windows and in Wine. Not yet with a game or the wheel |
| Thrustmaster T150 | ❌ Not tried. Automatic tests only |
| Every other game | ❌ Not tried |

## How it works

```mermaid
flowchart LR
    W[TMX wheel] <-->|USB joystick| P[ETS2 / ATS plugin] <--> E[Euro Truck, American Truck]
    W <-->|USB joystick| S[Background service] <--> D[Add-on in the game's folder] <--> G[Windows game]
    W -->|USB joystick| M[Mac games]
    W <-->|USB joystick| A[Control panel] -->|keys| K[Any other game]
```

The TMX starts in an Xbox mode that macOS can't use. Two small USB commands turn it into a normal joystick, until you unplug it. After that, any program can read it, but macOS has no way to send it forces. So the plugin, the service and the app each talk to the motor directly, and take turns.

More: [tools](docs/tools.md) · [ETS2 plugin](docs/ets2_plugin.md) · [USB protocol, with proof](docs/protocol.md) · [research and sources](docs/research.md)

## Contributing

The most useful thing is trying a game and [telling me how it went](https://github.com/SSoggyTacoMan/tmx-mac/issues/new?template=game.yml). To add a game to the library, edit [app/games.json](app/games.json).

```bash
make unit       # portable C tests on Linux or macOS, with address and undefined behavior sanitizers
make test       # all tests on macOS, no wheel needed, nothing is sent to one
make app        # the control panel, in build/
make pictures   # photographs every page, for the README
```

Every change is built and tested on macOS 15 and 26, on Windows and in Wine.

## Privacy

No accounts and no tracking. The app goes online for two things: cover art from Steam's servers for games that aren't in your Steam library, and a version check on GitHub when you ask for it.

## Credits

Force feedback for Windows games is [crossover-wheel](https://github.com/renaudallard/crossover-wheel) by Renaud Allard (BSD 2-Clause), with the TMX added. [What was changed](third_party/crossover-wheel/TMX-MAC.md).

The wheel's commands were worked out from the work of others, mainly crossover-wheel, [TMX-driver](https://github.com/emtek995/TMX-driver), [hid-tmx](https://github.com/PhrolovaMoe/hid-tmx) and [t150_driver](https://github.com/scarburato/t150_driver). [All sources](docs/research.md#8-sources).

Everything outside `third_party/` is under the [MIT licence](LICENSE). The SCS SDK headers are © SCS Software, under [their own licence](third_party/scs_sdk_1_17/sdk_license.txt). Game covers belong to their owners. The 3D wheel was modelled for this app. The names and logos on it belong to Thrustmaster, Microsoft and Sony.

Not affiliated with Thrustmaster, Microsoft, SCS Software or Valve.
