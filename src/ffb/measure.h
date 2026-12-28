#ifndef MEASURE_H
#define MEASURE_H

#include <stdbool.h>
#include <stdio.h>

#include "tmx_wheel.h"

/*
 * Finds out, with the smallest forces that work, how the wheel reacts: which
 * way a force turns it, whether the spring centres, whether repeating an
 * effect is smooth, and whether forces end by themselves if we go silent.
 *
 * The wheel must be free to turn, with nobody touching it.
 */

struct measure_io {
    tmx_write write;
    void *ctx;
    double (*now)(void *ctx);
    int (*steering)(void *ctx);              /* 0..65535, or -1 if the wheel is gone */
    bool (*wait_ms)(void *ctx, unsigned ms); /* false when the user wants to stop */
    FILE *trace;                             /* optional: time, steering and command */
};

struct measure_result {
    float moving_force;  /* smallest share of full force that moved it, 0 = none did */
    int positive_moves;  /* +1: a positive level turns right (steering value rises), -1: left */
    bool spring_centres;
    float hold_offset;   /* steering counts away from centre while spring and force balance */
    float hold_ripple;   /* how much that offset varies while effects are repeated */
    bool ends_by_itself; /* forces ended although we never sent a stop */
    float damper_ratio;  /* travel with the damper on, compared to without */
};

/* Always ends all forces before it returns. False if it had to stop early. */
bool measure_run(const struct measure_io *io, FILE *out, struct measure_result *r);

#endif
