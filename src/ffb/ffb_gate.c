#include "ffb_gate.h"

void ffb_gate_init(struct ffb_gate *g, ffb_sink sink, void *ctx)
{
    *g = (struct ffb_gate){.sink = sink, .ctx = ctx};
}

void ffb_gate_submit(struct ffb_gate *g, double now, struct ffb_command c)
{
    g->last_time = now;
    g->live = true;
    g->sink(g->ctx, ffb_command_clamp(c));
}

void ffb_gate_tick(struct ffb_gate *g, double now)
{
    /* Written so that a NaN time or a clock that ran backwards also stops the wheel. */
    if (g->live && !(now >= g->last_time && now - g->last_time <= FFB_STALE_AFTER_S))
        ffb_gate_stop(g);
}

void ffb_gate_stop(struct ffb_gate *g)
{
    g->live = false;
    g->sink(g->ctx, (struct ffb_command){0});
}
