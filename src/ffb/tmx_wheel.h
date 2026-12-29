#ifndef TMX_WHEEL_H
#define TMX_WHEEL_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "ffb_model.h"

/*
 * Force-feedback session with a TMX in HID mode: turns ffb_command into the
 * packets of docs/research.md 1.4. No I/O of its own, packets go to a writer.
 *
 * FAIL-SAFE: the wheel keeps playing an effect after the program that started
 * it has died. So every effect is uploaded with a short length and has to be
 * started again and again. If we crash, the forces end by themselves.
 *
 * Not thread safe.
 */

#ifdef __cplusplus
extern "C" {
#endif

enum {
    TMX_PACKET_MAX = 15,
    TMX_EFFECT_MS = 1000, /* forces end this long after the last sign of life */
    TMX_REPLAY_MS = 400,
    TMX_GAIN_MAX = 0x80,
    TMX_LEVEL_MAX = 64, /* constant force the Windows driver sends for 100% */
    TMX_SPRING_SATURATION = 84,
    TMX_DAMPER_SATURATION = 100,
    TMX_ROTATION_MIN = 270,
    TMX_ROTATION_MAX = 900,
    T150_ROTATION_MAX = 1080,
};

enum tmx_slot { TMX_SLOT_SPRING, TMX_SLOT_DAMPER, TMX_SLOT_FORCE, TMX_SLOT_COUNT };

/* Returns false if the packet did not reach the wheel. */
typedef bool (*tmx_write)(void *ctx, const uint8_t *packet, size_t len);

struct tmx_wheel {
    tmx_write write;
    void *ctx;
    int force_sign; /* +1 or -1: which level sign turns the wheel right */
    int rotation_max; /* a TMX's, until somebody knows better */
    bool active;
    double last_play;
    struct ffb_command sent;
};

/*
 * The last check before a packet leaves: true only for packets this project
 * means to send, inside the hard limits of ffb_model.h. Everything else,
 * including every firmware or mode command, is refused.
 */
bool tmx_packet_allowed(const uint8_t *p, size_t len);

void tmx_wheel_init(struct tmx_wheel *w, tmx_write write, void *ctx, int force_sign);

/* Switches the built-in centring spring off. Works outside a session too. */
bool tmx_wheel_release(struct tmx_wheel *w);

/* How far the wheel turns, lock to lock. Brought into the limits above. */
bool tmx_wheel_rotation(struct tmx_wheel *w, int degrees);

/* Cleans up whatever an earlier program left, then starts all effects at zero. */
bool tmx_wheel_start(struct tmx_wheel *w, double now, uint8_t gain);

/* Call at least every TMX_REPLAY_MS. Sends only what changed. */
bool tmx_wheel_apply(struct tmx_wheel *w, double now, struct ffb_command c);

/* Ends all forces and the session. Tries every packet even if some fail. */
bool tmx_wheel_stop(struct tmx_wheel *w);

#ifdef __cplusplus
}
#endif

#endif
