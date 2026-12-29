/*
 * tmx.h - Thrustmaster TMX identity. Added by tmx-mac, not part of upstream.
 *
 * In joystick mode its report descriptor is byte for byte the T150's and it
 * takes the T150's packets, measured on hardware: see docs/protocol.md in
 * tmx-mac. It turns 900 degrees rather than 1080.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef TMX_H
#define TMX_H

#define TMX_VID			0x044fu
#define TMX_PID			0xb67fu
#define TMX_RANGE_MAX		900u

/*
 * Whoever holds a lock on this file, below the home folder, has the wheel to
 * itself, and the daemon lets go of it until the lock is gone. The ETS2 plugin
 * and the control panel take it. src/ffb/wheel_lock.c is their side.
 */
#define TMX_LOCK_REL		"/Library/Application Support/tmxffb/wheel.lock"

#endif /* TMX_H */
