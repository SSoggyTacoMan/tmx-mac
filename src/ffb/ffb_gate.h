#ifndef FFB_GATE_H
#define FFB_GATE_H

#include "ffb_model.h"

/*
 * The only way from the force model to an output. It clamps every command,
 * and sends zero when told to stop or when commands stop arriving.
 *
 * The caller passes the time in, in seconds. Not thread safe: a real wheel
 * output must call ffb_gate_tick() from a thread that keeps running when the
 * game hangs, and needs a lock around all calls.
 */

#ifdef __cplusplus
extern "C" {
#endif

#define FFB_STALE_AFTER_S 0.25

typedef void (*ffb_sink)(void *ctx, struct ffb_command c);

struct ffb_gate {
    ffb_sink sink;
    void *ctx;
    double last_time;
    bool live; /* the last thing sent may be non-zero */
};

void ffb_gate_init(struct ffb_gate *g, ffb_sink sink, void *ctx);
void ffb_gate_submit(struct ffb_gate *g, double now, struct ffb_command c);
void ffb_gate_tick(struct ffb_gate *g, double now);
void ffb_gate_stop(struct ffb_gate *g); /* always sends zero, even if already stopped */

#ifdef __cplusplus
}
#endif

#endif
