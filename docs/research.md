# Research: Thrustmaster TMX on macOS

2026-12-25. Covers GIP, the TMX's USB modes, what macOS and Steam do with the wheel, and what ETS2 for Mac can do.

How sure each claim is:

- **observed**: seen on this Mac, with the file named.
- **documented**: official documentation, an official SDK, or the published source code itself.
- **reported**: measured or logged by someone else on real hardware.
- **inferred**: my conclusion from the above, not tested.
- **unknown**: nobody I found has established it.

## Summary

1. **The TMX has a normal HID joystick mode.** It powers up as a GIP device (`B67E`). Two small vendor requests move it to `B65D` and then `B67F`, which is a HID joystick with steering, pedals, 13 buttons and a hat. Thrustmaster's Windows driver does exactly this. (reported by several independent sources; not tried on this Mac)
2. **ETS2 should be able to use `B67F` directly**, through its own HID code, with no plugin. (inferred)
3. **Force feedback in `B67F` uses the same protocol as the T150**, which is public. A T150 is already driven from macOS userspace without root or SIP changes. (reported)
4. **Steam Input is unlikely to be a quick win.** Steam's code reads the wheel's reports as if they came from a gamepad, so steering should land on the left trigger and jump around. (inferred, needs a test)
5. **ETS2 for Mac cannot send force feedback itself.** It does load telemetry and input plugins, so telemetry-driven force feedback is possible. (observed in the binary, plus reports)
6. **macOS has no support for this wheel**, and a free developer account cannot create a virtual controller. (observed / documented)

**Recommended route:** try the switch to `B67F` first. Keep the userspace GIP host as the fallback. Section 5 compares the two.

### Outcome on this Mac (2026-12-28)

The text below is the research as written before the wheel was tested. What the tests showed:

- Points 1, 2 and 3 of the summary are **confirmed**. Proof is in `protocol.md`.
- The recommended route A works. The GIP fallback is not needed.
- The Steam Input test (4.4) no longer matters: in joystick mode the game sees the wheel itself.
- ETS2 names the joystick by a memory address, so the plugin has its own input half (`ets2_plugin.md`).
- The five extra packets of 1.2 turned out not to be needed.

## 1. TMX USB modes

### 1.1 Three identities

| Product ID | Product string | Interface | Endpoints | What it is |
|---|---|---|---|---|
| `B67E` | Thrustmaster TMX GIP Racing Wheel | `FF/47/D0` | interrupt OUT `01`, IN `81`, 64 bytes, 4 ms | GIP, the power-on mode |
| `B65D` | Thrustmaster FFB Wheel | HID | interrupt IN `82` 2 ms, OUT `01` 4 ms | short-lived in-between mode shared by many Thrustmaster wheels |
| `B67F` | Thrustmaster TMX Racing Wheel | HID | interrupt IN `82` 2 ms, OUT `01` 4 ms | native HID joystick, the mode with force feedback |

- The `B67E` identity and interface class are **observed** here. The endpoints and the other two rows are **reported**, from USB logs of the Windows driver starting a real TMX [S1].
- The same chain appears in a VirtualHere log, where `B67E` has the same `bcdDevice` 1.01 as this wheel [S2], in a Linux kernel log [S3], and in four Linux projects [S4 to S7].
- hid-tmx also lists `B67D` as a bootloader ID [S7]. We should never need it.
- The MODE button is not involved. It only swaps gas and clutch (see `mac_probe_findings.md`).

### 1.2 The switch

Both steps are vendor control requests with no data. As raw setup packets:

| Step | Sent to | Setup bytes | Fields | Result |
|---|---|---|---|---|
| 1 | `B67E` | `41 53 01 00 00 00 00 00` | type `0x41`, request `0x53` (83), value `0x0001` | re-enumerates as `B65D` |
| 2 | `B65D` | `41 53 07 00 00 00 00 00` | same, value `0x0007` | re-enumerates as `B67F` |

- **documented** in the source of tmdrv, TMX-driver and hid-tmx [S1, S4, S7], and in the tmx_driver and NKkrisz READMEs [S5, S6].
- **reported** independently by the Windows log: it shows the same direction, recipient, values and order. It does not print the request number, so `0x53` rests on the Linux sources and on the sibling wheels below.
- The request may end in an error such as "not responding". That is normal, because the wheel leaves the bus as soon as it accepts. (reported [S7, S8])
- Sibling wheels use the same request with another value: T150 `0x0006`, T300RS `0x0005`, TS-PC `0x0009`. (documented [S8 to S10])
- hid-tmx warns that the wheel may still be calibrating after it reaches `B67F`, so **expect the rim to spin by itself. Hands off.**
- Unplugging should bring back `B67E`: the logs and guides all start there on every plug-in. (reported)

**A difference from Windows to keep in mind.** In `B65D`, before step 2, the Windows driver also sends five packets to the interrupt OUT endpoint: `42 01`, `0A 04 90 03`, `0A 04 00 0C`, `0A 04 12 10` and `0A 04 00 06`, padded with zeros. (reported [S1]) Linux's `hid-thrustmaster` sends the same five to every wheel in `B65D`, to avoid a crash seen with a T300RS. (documented [S9]) tmdrv and hid-tmx do not send them to a TMX. (documented [S4, S7]) A T150 stayed very stiff when they were left out, though its owner later put the stiffness down to the centring spring. (reported [S8])

`tmx-switch` does **not** send them, and the wheel works without them.

Where the sources disagree:

- One developer says `0x0007` on its own was enough [S11]. The comment is ambiguous about which mode the wheel was in. Use the two steps the Windows driver uses.
- The Linux kernel and hid-tminit list the TMX with value `0x0001` but leave it commented out, because one request is not enough for it [S9, S12].
- There is a read-only model query (`C1 49`, value 0). A TMX answers `47 00 41 00 00 00 07 04` [S1, S12]. The Windows log shows that answer already in `B67E`, while [S11] says the query fails there. Do not depend on it.

### 1.3 Input report in `B67F`

The report descriptor is 130 bytes and byte-for-byte the same as a T150's (firmware 35). I compared the bytes in [S1] with the file in [S13].

Report ID `0x07`, 15 bytes including the ID:

| Bytes | Field | Range | On a 2-pedal TMX |
|---|---|---|---|
| 1-2 | X | 0-65535 | steering |
| 3-4 | Y | 0-1023 | left pedal, brake [S14] |
| 5-6 | Rz | 0-1023 | right pedal, gas [S14] |
| 7-8 | Slider | 0-1023 | third pedal, unused with 2 pedals [S14] |
| 9-10 | constant | | |
| 11-13 | buttons 1-13, then padding | | |
| 14, low half | hat | 0-7, `F` = released | d-pad |

- One TMX report from the Windows log: `07 90 82 FF 03 FF 03 FF 03 00 00 00 00 00 0F`. Steering is near centre and all three pedal axes read 1023, so **released pedals probably read maximum**. (reported; whether the pedals were released is inferred)
- The top-level collection is Generic Desktop / Joystick (page 1, usage 4).

### 1.4 Output packets in `B67F`

All little-endian. What this project sends is in `src/ffb/tmx_wheel.c`.

| First bytes | Length | Meaning | Best evidence |
|---|---|---|---|
| `42 04` / `42 00` | 2 | an application takes / releases the wheel | hid-tmx on TMX; measured on a T150 [S7, S8] |
| `40 03 lo hi` | 4 | strength of the built-in centring spring, 0-100 | measured on a T150 [S8] |
| `40 04 v 00` | 4 | keep the centring spring while an application has the wheel | T150 driver, hid-tmx [S7, S13] |
| `40 11 lo hi` | 4 | rotation range, `FFFF` = 1080 degrees, `D555` = 900 | Windows log on a TMX sends `40 11 55 D5` [S1] |
| `43 g` | 2 | overall gain, `00` to `80` | T150 captures, hid-tmx [S7, S8] |
| `02`, `03`, `04`, `05` | 9, 4, 8, 11 | effect parameters: envelope, constant, periodic, spring or damper | hid-tmx, T150 driver [S7, S13] |
| `01` | 15 | commit an effect: slot, type, duration, addresses | same |
| `41 slot mode count` | 4 | play or stop an effect | same |

Two T150 findings that probably apply to the TMX as well:

- **The centring spring runs whenever no application has the wheel.** After the switch the wheel may feel stiff until `42 04` or `40 03 00 00` is sent. ETS2 will not send either. (reported on T150 [S8])
- **Effects do nothing before `42 04`.** (reported on T150 [S8])

### 1.5 Who supports the TMX

| Project | TMX support |
|---|---|
| tmdrv [S4] | does the two-step switch |
| scarburato/t150_driver [S13] | `hid-t150` binds both T150 `B677` and TMX `B67F`. The plan's "covers TMX" claim is correct, but only for HID mode |
| gamingdoom/tmx_driver, NKkrisz fork [S5, S6] | TMX versions of that driver, partial force feedback |
| PhrolovaMoe/hid-tmx [S7] | TMX only: switch, input and, by its README, full force feedback |
| reiokr/tmx-t150-panel [S14] | Linux control panel, tested on a real TMX |
| hid-tmff2 | none, there is no mention of the TMX in its source |
| Linux `xpad` | binds `B67E` by class as a "Generic X-Box pad", which "can't provide the steering input or all 3 pedals" [S3] |
| xone | lists third-party racing wheels as unsupported [S15] |
| `xbox_gip` patches, v3, March 2026 [S16] | generic GIP wheel input; force feedback still on the to-do list |

### 1.6 Thrustmaster's Windows driver and GIP

- The official package binds `B67E` with `tmResetMin.inf` and names the device "Thrustmaster TMX Racing Wheel (GIP_MODE_SELECTOR)". (reported by a driver catalogue [S17])
- So on a PC the GIP mode exists to be left. The driver moves the wheel to `B67F` and works there.
- Microsoft's own API agrees. `RacingWheel` supports GIP wheels "without force feedback support" and lists the TMX among the wheels whose force feedback needs HID access. (documented [S18])

### 1.7 Doing the switch from macOS

- Apple's header says `DeviceRequestTO` works without opening the device. (documented, `IOUSBLib.h`)
- A T150 owner on macOS 26 sent both the model query and the switch as an ordinary user, with Apple's IOKit USB API and without opening the device. The wheel switched. (reported [S8])
- A TS-PC project does the same with value `0x0009`. (reported [S10])
- So no root, no libusb and no entitlement should be needed. (inferred for the TMX on macOS 27.4)
- Each re-enumeration may bring up the macOS "Allow accessory to connect?" prompt, because Apple laptops ask about new USB devices. (documented [S19]; that it happens here is inferred)
- Plan to quit Steam first. It holds `B67E` exclusively (observed), and whether the request gets through anyway is unknown.

## 2. GIP

Everything in 2.1 to 2.5 is **documented** by Microsoft: the USB spec [S20] and the wheel spec H001861 inside the GIP documentation archive [S21]. None of it has been seen from this wheel yet.

### 2.1 Packet header

| Byte | Meaning |
|---|---|
| 0 | message type: bits 7-5 data class, bits 4-0 number |
| 1 | flags: `80` fragment, `40` first fragment, `20` system message, `10` please acknowledge, bits 2-0 sub-device |
| 2 | sequence number, never 0 |
| 3 | payload length; bit 7 set means another length byte follows |
| 4+ | total length or offset, only on fragments; then the payload |

Packets are at most 64 bytes. Headers sent to the device must have an even length.

### 2.2 Startup

1. The device sends Hello (`02 20 seq 1C` + 28 bytes: device ID, vendor, product, firmware) every 500 ms until the host answers.
2. The host may ask for metadata with `04 20 01 00`. The answer comes in fragments that the host acknowledges with message `01`.
3. The host sends Start: `05 20 seq 01 00`.
4. The device sends its status (`03`), then its first input report.

The device must not send input before Start. **A purely passive listener would therefore see Hello packets and nothing else.**

### 2.3 Wheel state report (`20 00 seq 11` + 17 bytes or more)

| Payload byte | Field |
|---|---|
| 0 | `80` Y, `40` X, `20` B, `10` A, `08` View, `04` Menu |
| 1 | `20` right paddle, `10` left paddle, `08` right, `04` left, `02` down, `01` up |
| 2-3 | steering, 0 = full left |
| 4-5 | throttle, 0 = released |
| 6-7 | brake, 0 = released |
| 8-9 | clutch |
| 10 | handbrake |
| 11 | shifter type (bits 7-5), highest gear (bits 4-0) |
| 12 | gear, 0 neutral, `FF` reverse |
| 13-14 | current rotation range in degrees |
| 15 | power level |
| 16 | connected: `80` throttle, `40` brake, `20` clutch, `10` handbrake; `08` motor power present |

Values are unsigned little-endian. Pedals here rest at 0, the opposite of `B67F`.

### 2.4 Static configuration (`21 00 seq 0B` + 11 bytes or more)

Payload bytes 0-4 give the number of bits used for steering, throttle, brake, clutch and handbrake. Bytes 5-8 give the minimum and maximum range in degrees. Byte 9 says which axes support force feedback (bit 0 = steering). Byte 10 holds capability bits.

### 2.5 Host commands for wheels

| Message | Meaning |
|---|---|
| `0A 00 seq 03 00 00 00` | send me the static configuration and the current state |
| `0A 00 seq 03 01 lo hi` | set the rotation range in degrees |
| `0A 00 seq 03 02 pp 00` | set the motor power level |
| `0A 00 seq 03 03 a b` | vibration motors |
| `0B`, `0C`, `0D` | force feedback: write memory, start or stop equations, upload an equation |

GIP force feedback is unusual: the host uploads small programs ("equations") that the wheel runs in a loop [S21, H001443]. Whether the TMX implements it is **unknown**; its static configuration would say. No Windows software I found uses it for this wheel.

Message `0A` means two things. With flag `20` it is the Guide button light. With flag `00` it is the wheel command above.

### 2.6 Authentication and keep-alive

- Not needed for wired use on a PC. The spec has an opt-out, and Windows dropped the USB requirement in version 21H2. (documented [S20])
- xpad and SDL send "authentication done" (`06 20 seq 02 01 00`) without doing any. (documented in source)
- Keep-alive does not apply to USB devices. (documented [S21])

### 2.7 Existing implementations

| Project | What it shows |
|---|---|
| Linux `xpad`, SDL | Start, light and "authentication done" are enough for wired pads. Both read every report as a gamepad |
| 360Controller (Mac, 2018) | read 17-byte reports as a wheel, with steering, gas and brake where 2.3 puts them. A TMX owner said it worked in ETS2 on macOS 10.13 [S22]. It was a kernel extension and no longer loads |
| `xbox_gip`, madCatzWindowsBridge [S16, S23] | complete wheel input over GIP |
| gipbridge, xbox-controller-driver-macos [S24] | userspace GIP on current macOS for gamepads. Both use libusb and `sudo` |
| moonlight-qt pull request 1931 [S35], closed without merging | the same with Apple's IOUSBHost and no special privileges, tested on an 8BitDo pad |

The 360Controller report is the best sign that the TMX sends standard wheel reports after a plain Start. (inferred: the owner did not post packets)

## 3. macOS

| Question | Answer |
|---|---|
| Does the built-in Xbox driver match the TMX? | No. `XboxGamepad.dext` lists four Microsoft product IDs and nothing else. (observed, `captures/apple_gamecontroller_27.4.txt`) |
| Does `GCRacingWheel` support it? | No. The only concrete wheel class is for Logitech. (observed, same file) |
| Can we present a virtual wheel to every game? | Not with a free account. An Apple engineer confirmed in March 2026 that both ways of doing it need entitlements from the paid program. (documented [S25]) This confirms D1 |
| `ForceFeedback.framework`? | It needs a plugin for each wheel (reported [S36]), and ETS2 does not use it (observed). A dead end for ETS2 |

One report disagrees: Torqer says the TMX is "recognized as" an input device on macOS [S28]. On this Mac it is not, at least in its power-on mode.

## 4. ETS2 on macOS

### 4.1 What the Mac build can do

Version 1.62.4.2s. "Binary" means `captures/ets2_static_1.62.4.2.txt`.

| Capability | Answer | Evidence |
|---|---|---|
| Architecture | x86_64 only, so plugins must be x86_64 too | binary (observed) |
| Sees the wheel in `B67E` | no. It imports only HID functions, and the wheel is not a HID device in this mode | binary, `docs/protocol.md` (observed) |
| Sees the wheel in `B67F` | expected yes. It classifies HID page 1 usage 4 as "joystick", and a G29 with the same usage works on Mac [S26] | inferred |
| Sends force feedback itself | no. It imports no function that can write to a HID device, and no force-feedback framework | binary (observed); others report the same [S27, S28] |
| Loads telemetry plugins | yes | binary (observed), forum log [S29], working plugins [S27, S30] |
| Loads input plugins | yes, it looks up `scs_input_init` | binary (observed), SDK [S31] |
| Steam Input | supported, see 4.4 | SCS [S32] |

The force-feedback sliders in the game's settings have no effect on a Mac. (inferred from the missing imports)

### 4.2 Plugin location and naming

- **Folder:** `Euro Truck Simulator 2.app/Contents/MacOS/plugins/`, next to the binary. It does not exist yet on this Mac. (SDK readme [S31]; a Mac log shows this path [S29])
- **File name:** anything ending in `.so` or `.dylib`. The loader checks for `.so` first, then `.dylib`, and treats both the same. (observed in the binary)
- **Entry points:** at least one of `scs_telemetry_init` or `scs_input_init`. (observed)
- **Signing:** the game disables library validation, so an ad-hoc signed plugin should load. (entitlement observed; reported working [S27])
- On first load the game shows a warning about advanced SDK features [S27, S29].
- Copying into the app bundle may need the "App Management" permission for the terminal [S27].

### 4.3 Input plugins (only needed for the GIP route)

- The SDK's input API lets a plugin register a device with up to 400 inputs. (documented, SDK 1.17 [S31])
- A "semantical" device feeds game actions directly and needs no setup by the user. The names used in this Mac's own controls file are `steering`, `aforward`, `abackward` and `clutch`. (observed in `controls_osx.sii`)
- phonewheel is a working example on Windows [S33]. I found no Mac example.

### 4.4 Steam Input

What Steam did with the wheel on 2026-12-21 (observed, `captures/steam_tmx_log_2026-12-21.txt`):

- It opened the wheel through `SDL_JOYSTICK_HIDAPI_XBOX_ONE`, SDL's Xbox One **gamepad** driver, and treated it as an Xbox pad.
- ETS2 ran from 17:38 to 17:50, and Steam first opened the wheel at 18:05. **In the logs Steam has kept, ETS2 never ran while Steam had the wheel**, so they cannot answer the question. Steam does have a settings file for this wheel from March 2026, so it was connected before.

Why it should not give usable steering (inferred, from SDL at the exact commit Steam ships, `c53ff74f2`, and the report layout in 2.3):

| You move | Steam would see |
|---|---|
| steering, full lock to lock | left trigger, sweeping 0 to 100% about 64 times (if steering is 16-bit) |
| gas | right trigger, correct if the pedal uses 10 bits |
| brake | left stick, moving about 3% |
| nothing | possibly the Share button held down |

Linux `xpad` reads reports the same way, and a TMX owner there got no usable steering [S3].

Valve says Steam Input does not support racing wheels [S34]. SCS suggests turning generic controller support off for wheels [S32].

In `B67F` this problem should disappear: SDL has that ID on its list of wheels, and HID devices are not locked to one program. (inferred)

**A test for this** (wheel and power adapter plugged in):

1. Start Steam. Open its controller settings and the input test screen.
2. Turn the wheel slowly, then press gas, then brake. Note what moves on screen.
3. Turn on Steam Input for ETS2, start it, and look in Options > Controls. Does steering respond?

If turning the wheel moves one axis smoothly, the prediction is wrong and the quick win is real.

## 5. Routes compared

| | A. Switch to HID (`B67F`) | B. Stay in GIP (`B67E`) |
|---|---|---|
| Sent to the wheel | two known vendor requests, then possibly `42 04` and a centring-off command | the documented Start packet, possibly one report request |
| ETS2 input | normal in-game wheel setup | needs our own x86_64 input plugin |
| Steam running | should not matter after the switch | Steam grabs the wheel, so we must open it first or have the user exclude it in Steam |
| Force feedback | known protocol, already working on a T150 on macOS | unknown whether the wheel supports it |
| Other games | anything that reads HID joysticks | ETS2 and ATS only |
| Main risk | not yet tried on a TMX on macOS | more code, and Steam in the way |

**Recommendation: A first, B as fallback.** A is less work, helps more games, and is what the manufacturer's driver does.

For force feedback, a telemetry plugin computes the force and our own code sends it over HID. The game's own force feedback and Apple's `GCRacingWheel` are ruled out.

## 6. What the Windows captures should cover

The mode switch is already well understood, so the PC time is best spent on force feedback:

1. `init`: plug in and let the driver start. Confirms the request number `0x53` and the timing on this wheel.
2. `constant-low`, `spring`, `damper`, `gain-change`, `range-change`, `autocenter`: one action per file. Compare with 1.4.
3. `pedals-rest` and `steer-sweep` in `B67F`: which axis is which, and what released pedals read.
4. The firmware version. Do not update the firmware.

GIP captures are only worth making if route A fails.

## 7. Still unknown

- Whether the switch works on this Mac, and whether macOS asks for permission at each step.
- Whether the wheel feels stiff after the switch until `42 04` is sent.
- What ETS2 does with pedals that rest at maximum. It has invert options, so this is probably fine.
- The GIP details of this wheel: bit widths, whether it supports GIP force feedback.
- Whether Steam's built-in device blacklist (the setting exists in `steamclient.dylib`) stops it from locking the wheel.

## 8. Sources

Code was read for facts only. Nothing was copied.

| Ref | Source | Version, licence |
|---|---|---|
| S1 | [emtek995/TMX-driver](https://github.com/emtek995/TMX-driver), `wheel.log` and `wheel2.log`: the Windows driver starting a real TMX | `7e23d9a`, MIT |
| S2 | [VirtualHere forum, node 4240](https://www.virtualhere.com/node/4240) | |
| S3 | [Thrustmaster TMX on Linux](https://read.crim.ist/thrustmaster-tmx-linux) | July 2025 |
| S4 | [tmdrv](https://gitlab.com/her0/tmdrv), `tmdrv_devices/thrustmaster_tmx.py` | `ee34f51`, GPL |
| S5 | [gamingdoom/tmx_driver](https://github.com/gamingdoom/tmx_driver) | `cad49a1`, GPL |
| S6 | [NKkrisz/Thrustmaster_TMX_Linux_Driver](https://github.com/NKkrisz/Thrustmaster_TMX_Linux_Driver) | `afebf74`, GPL |
| S7 | [PhrolovaMoe/hid-tmx](https://github.com/PhrolovaMoe/hid-tmx) | `ae77846`, GPL-2.0 |
| S8 | [renaudallard/crossover-wheel](https://github.com/renaudallard/crossover-wheel), `docs/RESEARCH.md`: T150 on macOS | `7d19555`, BSD-style |
| S9 | Linux [`hid-thrustmaster.c`](https://github.com/torvalds/linux/blob/master/drivers/hid/hid-thrustmaster.c) | GPL-2.0 |
| S10 | [Mr-Plus/Thrustmaster-Wheel-MacOs](https://github.com/Mr-Plus/Thrustmaster-Wheel-MacOs): TS-PC on macOS | `4232fa7`, no licence stated |
| S11 | [hid-tmff2 issue 159](https://github.com/Kimplul/hid-tmff2/issues/159) | May 2025 |
| S12 | [scarburato/hid-tminit](https://github.com/scarburato/hid-tminit) | `9375f6c`, GPL |
| S13 | [scarburato/t150_driver](https://github.com/scarburato/t150_driver) | `f7ecb30`, GPL |
| S14 | [reiokr/tmx-t150-panel](https://github.com/reiokr/tmx-t150-panel), `src/device.rs` | `2fd011f`, MIT |
| S15 | [dlundqvist/xone](https://github.com/dlundqvist/xone) | `31c30eb`, GPL-2.0 |
| S16 | [xbox_gip patch series v3](https://yhbt.net/lore/linux-input/20260310052017.1289494-1-vi@endrift.com/T/) | March 2026, GPL-2.0 |
| S17 | [DriverPack entry for `B67E`](https://driverpack.io/en/hwids/USB%5CVID_044F%26PID_B67E) | |
| S18 | [Microsoft: RacingWheel class](https://learn.microsoft.com/en-us/uwp/api/windows.gaming.input.racingwheel) | |
| S19 | [Apple: allow USB accessories to connect](https://support.apple.com/en-us/102282) | April 2026 |
| S20 | [MS-GIPUSB](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-gipusb/e7c90904-5e21-426e-b9ad-d82adeee0dbc) | v20240916, sha256 `7c5422b3...` |
| S21 | [GIP documentation archive](https://aka.ms/gipdocs): H001419, H001443, H001861 | sha256 `bfe0e08d...` |
| S22 | [360Controller issue 724](https://github.com/360Controller/360Controller/issues/724), code at `d6290c7` | GPL |
| S23 | [rmcruzv/madCatzWindowsBridge](https://github.com/rmcruzv/madCatzWindowsBridge) | `ee46d9f`, MIT |
| S24 | [gipbridge](https://github.com/ysSemanticSystems/gipbridge), [xbox-controller-driver-macos](https://github.com/golden-narwhal12/xbox-controller-driver-macos) | `cebc34c` (no licence stated), `be89d05` (MIT) |
| S25 | [Apple forum thread 820708](https://developer.apple.com/forums/thread/820708) | March 2026 |
| S26 | [SCS forum: G29 on macOS](https://forum.scssoft.com/viewtopic.php?t=252002) | 2018 |
| S27 | [ets2-g29-ffb-macos](https://github.com/AndreyZarembo/ets2-g29-ffb-macos): telemetry force feedback for a G29 in native Mac ETS2 | `3ef68ee`, MIT |
| S28 | [Torqer guide](https://torqer.app/sim-racing-on-apple-silicon-mac-the-complete-guide-2026/): sells force feedback for Mac; lists the TMX as input only | November 2026 |
| S29 | [SCS forum: SDK plugin on OSX](https://forum.scssoft.com/viewtopic.php?t=245964), with answers from SCS | 2017 |
| S30 | [truckermudgeon/scs-sdk-plugin](https://github.com/truckermudgeon/scs-sdk-plugin) | `c8910d6`, MIT |
| S31 | [SCS SDK](https://modding.scssoft.com/wiki/Documentation/Engine/SDK/Telemetry) | 1.17, sha256 `9bf8e893...` |
| S32 | [SCS on Steam Input](https://steamcommunity.com/app/227300/discussions/0/1639787494968692280/) | 2019 |
| S33 | [rohandacoder/phonewheel](https://github.com/rohandacoder/phonewheel) | `ed6cc81`, Apache-2.0 |
| S34 | [steam-for-linux issue 9303](https://github.com/ValveSoftware/steam-for-linux/issues/9303) | 2023 |
| S35 | [moonlight-qt pull request 1931](https://github.com/moonlight-stream/moonlight-qt/pull/1931) | July 2026, GPL |
| S36 | [erikg/g920-mac](https://github.com/erikg/g920-mac) | `84674af`, GPL-2.0 |
