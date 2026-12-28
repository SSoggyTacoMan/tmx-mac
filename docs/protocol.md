# TMX protocol: observed facts

Measured on one TMX with the 2-pedal set, on a MacBook Air M2 with macOS 27.4 ("this Mac" below).

Rule for this file: only what was seen on this Mac with this wheel, each line tagged with the file that proves it. What other people measured on other TMX units, and what the specifications say, is in `research.md`.

Last updated 2026-12-28.

## Status

Works on this Mac with this wheel: the mode switch, all inputs, spring, damper and constant force. Not tried: periodic effects, gain other than full. Never sent and not needed: GIP packets.

## USB identity (power-on mode)

| Fact | Value | Proof |
|---|---|---|
| Vendor / product ID | `0x044F` / `0xB67E` | `captures/ioreg_usb.txt:280,304` |
| Product string | `Thrustmaster TMX GIP Racing Wheel` (index 2) | `captures/ioreg_usb.txt:286,290` |
| Manufacturer string | `Thrustmaster` (index 1) | `captures/ioreg_usb.txt:281,302` |
| Serial number string | present (index 3) | `captures/ioreg_usb.txt:287` |
| bcdDevice / bcdUSB | `0x0101` / `0x0200` | `captures/ioreg_usb.txt:284,293` |
| Device class / subclass / protocol | `FF / FF / FF` | `captures/ioreg_usb.txt:282,292,298` |
| Speed, endpoint 0 packet size | full speed 12 Mbps, 64 bytes | `captures/ioreg_usb.txt:279,285` |
| Configurations | 1, and configuration 1 is active | `captures/ioreg_usb.txt:288,301` |
| Interface 0 class / subclass / protocol | `FF / 47 / D0` (decimal 255 / 71 / 208) | `captures/steam_tmx_log_2026-12-21.txt`, line starting `Added HIDAPI device`; the last three bytes of `UsbDeviceSignature` in `captures/ioreg_usb.txt:289` agree |

`FF / 47 / D0` is the interface triple Microsoft assigns to GIP, so the wheel really is a GIP device in this mode.

## Behaviour

| Fact | Proof |
|---|---|
| The wheel is not a HID device in this mode | no TMX entry in `captures/ioreg_hid.txt`, `captures/ioreg_hid_nosteam.txt` or `captures/hidutil_list.txt` |
| No Apple driver claims it; GameController lists 0 controllers and 0 racing wheels | `docs/mac_probe_findings.md` (script output was not saved) |
| It stays in this mode if left alone: no change in two 5-minute watches | `captures/mode_watch.log`, `captures/mode_watch2.log` |
| While Steam runs, Steam holds the device exclusively | `UsbExclusiveOwner` in `captures/ioreg_usb.txt:297`, gone in `captures/ioreg_usb_nosteam.txt` |
| Steam opens it with SDL's Xbox One gamepad driver and gives it a gamepad mapping | `captures/steam_tmx_log_2026-12-21.txt` (18:05:24 and 18:28:46) |

## USB descriptors

| Mode | Interface | Endpoints | Proof |
|---|---|---|---|
| `B67E`, power-on | `FF/47/D0` | interrupt OUT `01` and IN `81`, 64 bytes, interval 4 | `captures/usb_descriptors.txt` |
| `B67F`, joystick | HID, `03/00/00`, 130-byte report descriptor | interrupt IN `82` interval 2, OUT `01` interval 4, 64 bytes | `captures/usb_descriptors_b67f.txt` |

In `B67F` the product string is `Thrustmaster TMX Racing Wheel`, bcdDevice is `0x0100` and there is **no serial number**. The report descriptor is byte for byte the published one (`captures/ioreg_hid_b67f.txt` against `tests/fixtures/b67f_report_descriptor.txt`).

## Mode switch

| Sent to | Bytes | Result |
|---|---|---|
| `B67E` | `41 53 01 00 00 00 00 00` | comes back as `B65D` |
| `B65D` | `41 53 07 00 00 00 00 00` | comes back as `B67F` |

Both requests end in a stall (`0xe000404f`). That is normal. Proof: `captures/tmx_switch_first_run.txt`. The owner noticed no macOS permission prompt. The five extra packets that Windows sends in `B65D` are not needed.

## Input report in `B67F`

Report `07`, 15 bytes, sent only when something changes. Proof: `captures/reports/controls_1.txt`; the owner moved the controls in a known order.

| Bytes | Control | Values |
|---|---|---|
| 1-2 | steering | 0-65535, right is higher, centre about 32768 |
| 3-4 | left pedal, brake | 1023 released, 0 pressed |
| 5-6 | right pedal, gas | 1023 released, 0 pressed |
| 7-8 | third pedal | always 1023, not fitted |
| 11 bit 0, 1 | left, right paddle | buttons 1, 2 |
| 11 bit 4, 12 bit 0, 11 bit 2, 12 bit 1 | A, B, X, Y | buttons 5, 9, 3, 10 |
| 14, low half | d-pad | 0 up, 2 right, 4 down, 6 left, F released |

Buttons 4, 6, 7, 8, 11, 12 and 13 have not been pressed yet.

## Force feedback in `B67F`

Sent with `IOHIDDeviceSetReport`, output, report ID 0, the raw packet, device opened shared. No root needed. Packets are in `src/ffb/tmx_wheel.c`.

| Fact | Proof |
|---|---|
| After the switch the wheel is very stiff. After `40 03 00 00` and a session it turns freely | the owner, by hand, before and after `measure_1` |
| A positive constant level turns the wheel **left** | `captures/ffb/measure_1.txt` |
| Below about 17.5% of full level the rim does not move; at 20% it does | same |
| The spring (`05`, type `4040`) pulls to the centre | same |
| The damper (`05`, type `4041`) cuts the travel of the same push to a quarter | same |
| An effect committed for 1000 ms ends by itself, and playing it again every 400 ms gives a steady force | same |
| Killing the program leaves no force behind | `captures/ffb/crash_1_reports.txt`: no movement after the force level was dropped 2.8 s later |
| The wheel turns 900 degrees after the switch. `40 11 ff 3f` sets 270, `40 11 55 d5` sets 900, and the reported position rescales at once | `captures/ffb/range_270_and_back.txt`: 1395 became 4650, a factor of 900/270 |
| Reading reports and sending forces at the same time works | `captures/ffb/drive_sim_2.txt` |

## Seen in ETS2 1.62

`[hid] Detected HID joystick 044f:b67f`, and the plugin's `loaded, telemetry 1.1`, in `game.log.txt` on 2026-12-28.

## Captures

The `ioreg_*`, `hidutil_list`, `steam_tmx_log` and `usb_profile` files are named as proof but are **not in the repository**, because they contain serial numbers and data about unrelated devices.

| File | What it holds |
|---|---|
| `captures/ioreg_usb.txt`, `captures/ioreg_hid.txt`, `captures/hidutil_list.txt` | Steam running, wheel plugged in (2026-12-21 18:05) |
| `captures/ioreg_usb_nosteam.txt`, `captures/ioreg_hid_nosteam.txt` | Steam quit, wheel plugged in (2026-12-21 18:08) |
| `captures/mode_watch.log`, `captures/mode_watch2.log` | product ID and class polled for 5 minutes each |
| `captures/steam_tmx_log_2026-12-21.txt` | what Steam logged about the wheel and ETS2 that evening, identifiers redacted |
| `captures/ets2_static_1.62.4.2.txt` | read-only inspection of the ETS2 binary |
| `captures/apple_gamecontroller_27.4.txt` | which Xbox pads and wheels macOS 27.4 supports itself |
| `captures/usb_profile.txt` | empty: `system_profiler` returned nothing |
| `captures/usb_descriptors.txt`, `captures/usb_descriptors_b67f.txt` | descriptors in both modes (2026-12-28) |
| `captures/ioreg_hid_b67f.txt` | HID registry in joystick mode |
| `captures/tmx_switch_first_run.txt` | the first mode switch |
| `captures/reports/` | input reports |
| `captures/ffb/` | motor test, simulated drives, crash test |
