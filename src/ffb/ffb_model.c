#include "ffb_model.h"

#include <math.h>
#include <string.h>

static const float MAX_DT = 0.1f; /* a longer gap is a stall or a jump, not driving */

static float clampf(float v, float lo, float hi) { return v < lo ? lo : v > hi ? hi : v; }

struct ffb_config ffb_config_default(void)
{
    return (struct ffb_config){
        .spring_standstill = 0.15f,
        .spring_fast = 0.45f,
        .damper_standstill = 0.30f,
        .damper_fast = 0.10f,
        .speed_scale = 12.0f,
        .lateral_gain = 0.05f,
        .bump_gain = 0.25f,
        .bump_deadzone = 0.10f,
        .force_limit = 0.30f,
        .slew_per_s = 2.0f,
    };
}

void ffb_model_reset(struct ffb_state *st) { memset(st, 0, sizeof *st); }

struct ffb_command ffb_command_clamp(struct ffb_command c)
{
    if (!isfinite(c.spring) || !isfinite(c.damper) || !isfinite(c.force))
        return (struct ffb_command){0};
    return (struct ffb_command){
        .spring = clampf(c.spring, 0, FFB_CAP_SPRING),
        .damper = clampf(c.damper, 0, FFB_CAP_DAMPER),
        .force = clampf(c.force, -FFB_CAP_FORCE, FFB_CAP_FORCE),
    };
}

static bool input_is_finite(const struct ffb_input *in)
{
    return isfinite(in->dt) && isfinite(in->speed) && isfinite(in->steering) && isfinite(in->lateral_accel) &&
           isfinite(in->deflection[0]) && isfinite(in->deflection[1]);
}

/* Cornering pushes the front wheels, and so the rim, back towards straight ahead. */
static float cornering_force(const struct ffb_config *cfg, const struct ffb_input *in)
{
    const float f = -cfg->lateral_gain * in->lateral_accel;

    /*
     * Turned left (positive) must give a push to the right (positive). If the
     * signs disagree, the force would pull further into the turn: drop it.
     */
    return f * in->steering > 0 ? f : 0;
}

/* A wheel that is suddenly pushed up tugs the rim towards its own side. */
static float bump_force(const struct ffb_config *cfg, const struct ffb_state *st, const struct ffb_input *in)
{
    if (!st->have_deflection || in->dt > MAX_DT || !in->on_ground[0] || !in->on_ground[1])
        return 0;
    const float left = (in->deflection[0] - st->deflection[0]) / in->dt;
    const float right = (in->deflection[1] - st->deflection[1]) / in->dt;
    const float diff = right - left;
    const float over = fabsf(diff) - cfg->bump_deadzone;

    return over > 0 ? copysignf(over, diff) * cfg->bump_gain : 0;
}

struct ffb_command ffb_model_step(const struct ffb_config *cfg, struct ffb_state *st, const struct ffb_input *in)
{
    if (!input_is_finite(in)) {
        ffb_model_reset(st);
        return st->last;
    }
    /* The game can draw several frames per physics step. Nothing new, so nothing changes. */
    if (in->dt <= 0)
        return st->last;

    const float slow = expf(-fabsf(in->speed) / fmaxf(cfg->speed_scale, 0.1f));
    const float limit = clampf(cfg->force_limit, 0, FFB_CAP_FORCE);
    const float slew = fmaxf(cfg->slew_per_s, 0) * fminf(in->dt, MAX_DT);
    const float target = clampf(cornering_force(cfg, in) + bump_force(cfg, st, in), -limit, limit);

    st->last = ffb_command_clamp((struct ffb_command){
        .spring = cfg->spring_fast + (cfg->spring_standstill - cfg->spring_fast) * slow,
        .damper = cfg->damper_fast + (cfg->damper_standstill - cfg->damper_fast) * slow,
        .force = clampf(target, st->last.force - slew, st->last.force + slew),
    });
    memcpy(st->deflection, in->deflection, sizeof st->deflection);
    st->have_deflection = true;
    return st->last;
}
