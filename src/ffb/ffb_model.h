#ifndef FFB_MODEL_H
#define FFB_MODEL_H

#include <stdbool.h>

/*
 * Turns truck telemetry into three wheel forces. Pure computation: no clock, no
 * I/O, no globals. Every number is a starting guess until tuned on the wheel.
 *
 * Signs: steering follows the SCS SDK, positive = left. Force and lateral
 * acceleration are positive = right.
 */

#ifdef __cplusplus
extern "C" {
#endif

/* Hard limits that no configuration can raise. 1.0 is everything the wheel can do. */
#define FFB_CAP_SPRING 0.6f
#define FFB_CAP_DAMPER 0.6f
#define FFB_CAP_FORCE 0.3f

struct ffb_config {
    float spring_standstill, spring_fast; /* centring strength at 0 and at high speed */
    float damper_standstill, damper_fast; /* heavy when parking, light on the road */
    float speed_scale;                    /* m/s over which the two values above blend */
    float lateral_gain;                   /* force per m/s^2 of cornering */
    float bump_gain;                      /* force per m/s of left/right suspension difference */
    float bump_deadzone;                  /* m/s ignored, so smooth roads stay silent */
    float force_limit;                    /* limit for cornering and bumps together */
    float slew_per_s;                     /* fastest change of the force */
};

struct ffb_input {
    float dt;              /* seconds of simulation since the last step, 0 if none passed */
    float speed;           /* m/s, negative in reverse */
    float steering;        /* -1..1 */
    float lateral_accel;   /* m/s^2 */
    float deflection[2];   /* front left and right suspension, metres, positive = wheel pushed up */
    bool on_ground[2];
};

struct ffb_command {
    float spring; /* 0..FFB_CAP_SPRING */
    float damper; /* 0..FFB_CAP_DAMPER */
    float force;  /* -FFB_CAP_FORCE..FFB_CAP_FORCE */
};

struct ffb_state {
    struct ffb_command last;
    float deflection[2];
    bool have_deflection;
};

struct ffb_config ffb_config_default(void);

/* Forgets the past. Use when driving starts, stops or jumps in time. */
void ffb_model_reset(struct ffb_state *st);

/* Any NaN or infinity in the input gives zero force and resets the state. */
struct ffb_command ffb_model_step(const struct ffb_config *cfg, struct ffb_state *st, const struct ffb_input *in);

/* Forces a command into the hard limits. A command with NaN or infinity becomes zero. */
struct ffb_command ffb_command_clamp(struct ffb_command c);

#ifdef __cplusplus
}
#endif

#endif
