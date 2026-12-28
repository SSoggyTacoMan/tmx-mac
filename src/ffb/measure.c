#include "measure.h"

#include <math.h>
#include <stdlib.h>

enum {
    CENTRE = 32768,
    START_WITHIN = 3000,   /* about 40 degrees at 900 degrees of range */
    TRAVEL_LIMIT = 9000,   /* about 125 degrees: anything beyond is a runaway */
    MOVED = 300,           /* about 4 degrees */
    STEP_MS = 10,
    PULSE_MS = 200,
};

struct run {
    const struct measure_io *io;
    FILE *out;
    struct tmx_wheel wheel;
    double start;
};

static int offset(const struct run *r) { return r->io->steering(r->io->ctx) - CENTRE; }

/* One control step. With silent set, nothing at all is sent, as if we had crashed. */
static bool step(struct run *r, struct ffb_command c, bool silent)
{
    const int pos = r->io->steering(r->io->ctx);
    const double t = r->io->now(r->io->ctx);

    if (pos < 0) {
        fprintf(r->out, "STOPPED: the wheel is gone.\n");
        return false;
    }
    if (abs(pos - CENTRE) > TRAVEL_LIMIT) {
        fprintf(r->out, "STOPPED: the wheel turned further than expected.\n");
        return false;
    }
    if (r->io->trace)
        fprintf(r->io->trace, "%.3f %d %.3f %.3f %.3f%s\n", t - r->start, pos, c.spring, c.damper, c.force,
                silent ? " silent" : "");
    if (!silent && !tmx_wheel_apply(&r->wheel, t, c)) {
        fprintf(r->out, "STOPPED: the wheel did not accept a packet.\n");
        return false;
    }
    if (!r->io->wait_ms(r->io->ctx, STEP_MS)) {
        fprintf(r->out, "STOPPED by you.\n");
        return false;
    }
    return true;
}

static bool hold(struct run *r, struct ffb_command c, unsigned ms)
{
    for (unsigned t = 0; t < ms; t += STEP_MS)
        if (!step(r, c, false))
            return false;
    return true;
}

static const struct ffb_command NONE = {0, 0, 0}, CENTRING = {0.4f, 0.1f, 0};

/* A short push, then time to coast. Returns the travel in *moved. */
static bool pulse(struct run *r, float force, float damper, int *moved)
{
    const int before = offset(r);

    if (!hold(r, (struct ffb_command){0, damper, force}, PULSE_MS) ||
        !hold(r, (struct ffb_command){0, damper, 0}, 300))
        return false;
    *moved = offset(r) - before;
    return true;
}

static bool find_force(struct run *r, struct measure_result *m)
{
    for (float force = 0.05f; force <= FFB_CAP_FORCE + 0.001f; force += 0.025f) {
        int moved;

        if (!pulse(r, force, 0, &moved))
            return false;
        fprintf(r->out, "  force %4.1f%%: moved %+d\n", force * 100, moved);
        if (abs(moved) >= MOVED) {
            m->moving_force = force;
            m->positive_moves = moved > 0 ? 1 : -1;
            return true;
        }
    }
    fprintf(r->out, "No force up to the limit moved the wheel. Is its power adapter connected?\n");
    return false;
}

static bool check_spring(struct run *r, struct measure_result *m)
{
    const int before = abs(offset(r));

    if (!hold(r, CENTRING, 1500))
        return false;
    const int after = abs(offset(r));

    m->spring_centres = after < before;
    fprintf(r->out, "Spring: %d away from centre before, %d after. %s\n", before, after,
            m->spring_centres ? "It centres." : "It does NOT centre.");
    return m->spring_centres;
}

/* Spring and force pull against each other, so the rim rests at an offset for as long as the force lasts. */
static bool check_hold_and_silence(struct run *r, struct measure_result *m)
{
    struct ffb_command c = CENTRING;
    int low = 1 << 20, high = -(1 << 20);

    c.force = fminf(m->moving_force * 1.5f, FFB_CAP_FORCE);
    if (!hold(r, c, 1500))
        return false;
    for (int i = 0; i < 200; i++) {
        const int o = offset(r);

        low = o < low ? o : low;
        high = o > high ? o : high;
        if (!step(r, c, false))
            return false;
    }
    m->hold_offset = (float)(low + high) / 2;
    m->hold_ripple = (float)(high - low);
    fprintf(r->out, "Held against the spring: offset %+.0f, varying by %.0f over 2 s.\n", m->hold_offset, m->hold_ripple);

    /* With the effects alive, dropping the force lets the spring pull the rim back. */
    const int held = abs(offset(r));

    if (!hold(r, CENTRING, 1000))
        return false;
    const int alive_return = held - abs(offset(r));

    /* The same after a long silence: if the effects have ended, the rim must not react. */
    if (!hold(r, c, 1000))
        return false;
    for (int i = 0; i < 150; i++)
        if (!step(r, c, true))
            return false;
    const int before = abs(offset(r));
    const uint8_t no_force[] = {0x03, 0x46, 0x00, 0x00};

    if (!tmx_packet_allowed(no_force, sizeof no_force) || !r->io->write(r->io->ctx, no_force, sizeof no_force))
        return false;
    for (int i = 0; i < 100; i++)
        if (!step(r, CENTRING, true))
            return false;
    const int silent_return = before - abs(offset(r));

    m->ends_by_itself = alive_return > MOVED / 2 && silent_return < alive_return / 4;
    fprintf(r->out, "Dropping the force: moved back %d with effects alive, %d after 1.5 s of silence. %s\n", alive_return,
            silent_return,
            m->ends_by_itself           ? "Forces end by themselves."
            : alive_return <= MOVED / 2 ? "Too little movement to tell."
                                        : "FORCES DO NOT END BY THEMSELVES.");
    return tmx_wheel_start(&r->wheel, r->io->now(r->io->ctx), TMX_GAIN_MAX) && hold(r, CENTRING, 1500);
}

static bool check_damper(struct run *r, struct measure_result *m)
{
    const float force = fminf(m->moving_force * 1.3f, FFB_CAP_FORCE);
    int free_travel, damped_travel;

    if (!pulse(r, force, 0, &free_travel) || !hold(r, CENTRING, 1500) || !hold(r, NONE, 200) ||
        !pulse(r, force, FFB_CAP_DAMPER, &damped_travel))
        return false;
    m->damper_ratio = free_travel ? (float)damped_travel / (float)free_travel : 1;
    fprintf(r->out, "Damper: the same push moved %+d without it and %+d with it.\n", free_travel, damped_travel);
    return hold(r, CENTRING, 1000);
}

bool measure_run(const struct measure_io *io, FILE *out, struct measure_result *m)
{
    struct run r = {.io = io, .out = out, .start = io->now(io->ctx)};
    const int pos = io->steering(io->ctx);

    *m = (struct measure_result){0};
    if (pos < 0 || abs(pos - CENTRE) > START_WITHIN) {
        fprintf(out, "Turn the wheel to about straight ahead first (it is at %d, centre is %d).\n", pos, CENTRE);
        return false;
    }
    tmx_wheel_init(&r.wheel, io->write, io->ctx, 1);
    bool ok = tmx_wheel_start(&r.wheel, io->now(io->ctx), TMX_GAIN_MAX);

    if (!ok)
        fprintf(out, "The wheel did not accept the start sequence.\n");
    ok = ok && find_force(&r, m) && check_spring(&r, m) && check_hold_and_silence(&r, m) && check_damper(&r, m);
    if (!tmx_wheel_stop(&r.wheel)) {
        fprintf(out, "WARNING: the stop sequence failed. Unplug the wheel if it still pushes.\n");
        ok = false;
    }
    return ok;
}
