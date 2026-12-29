# crossover-wheel, as used by tmx-mac

Force feedback for Windows games in Wine, by Renaud Allard: https://github.com/renaudallard/crossover-wheel, commit `1f4a4fa` (after v0.5.4), BSD 2-Clause, see `LICENSE`.

This is a subset: no menu bar app, no probes, no documentation. Read the original for how and why it works. Changes made here:

- `include/t150/tmx.h`, `src/t150d/wheel_t150.c`, `src/t150d/main.c`: the TMX is added. This build drives the TMX and the T150, and switches neither: `tmx-switch` does that, because the T150's value must never reach a TMX.
- `src/dll/`: the proxy recognises the TMX.
- `src/t150d/hid_darwin.c`: lets go of the wheel while the ETS2 plugin or the control panel has claimed it.
- `tests/`: the TMX is covered too.

Please report bugs in these files to tmx-mac first, not upstream.
