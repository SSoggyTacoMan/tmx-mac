/*
 * Runs the whole measurement against a simulated wheel that obeys the same
 * packets: mass, friction, a spring, a damper, a force, and effects that end
 * after their length.
 */
#include <stdlib.h>

#include "check.h"
#include "measure.h"

struct sim {
    double t, pos, speed;
    int sign, spring_sign;
    bool session, dead_motor, endless;
    double ends[3];
    int spring, damper, level, gain;
    double gone_at, interrupt_at;
    int packets;
};

static bool sim_write(void *ctx, const uint8_t *p, size_t len)
{
    struct sim *s = ctx;

    CHECK(tmx_packet_allowed(p, len));
    s->packets++;
    if (s->gone_at > 0 && s->t >= s->gone_at)
        return false;
    if (p[0] == 0x42)
        s->session = p[1] == 0x04 || (s->session && p[1] == 0x05);
    if (p[0] == 0x43)
        s->gain = p[1];
    if (p[0] == 0x05 && p[1] == 0x0e)
        s->spring = p[3];
    if (p[0] == 0x05 && p[1] == 0x2a)
        s->damper = p[3];
    if (p[0] == 0x03)
        s->level = (int8_t)p[3];
    if (p[0] == 0x41)
        s->ends[p[1]] = p[2] ? s->t + (s->endless ? 1e9 : 1.0) : 0;
    return true;
}

static double sim_now(void *ctx) { return ((struct sim *)ctx)->t; }

static int sim_steering(void *ctx)
{
    const struct sim *s = ctx;

    return s->gone_at > 0 && s->t >= s->gone_at ? -1 : (int)lround(fmin(fmax(s->pos, 0), 65535));
}

static bool sim_wait(void *ctx, unsigned ms)
{
    struct sim *s = ctx;

    for (unsigned i = 0; i < ms; i++) {
        double f = 0;
        const double dt = 0.001;

        if (s->session && !s->dead_motor) {
            if (s->t < s->ends[0])
                f -= s->spring_sign * fmin(fmax((s->pos - 32768) / 3000, -1), 1) * s->spring / 100.0;
            if (s->t < s->ends[1])
                f -= s->speed / 40000 * s->damper / 100.0;
            if (s->t < s->ends[2])
                f += s->sign * s->level / 64.0;
            f *= s->gain / 128.0;
        }
        const double friction = 0.08;
        double a = f - s->speed / 60000;

        if (fabs(s->speed) < 50 && fabs(f) < friction) {
            s->speed = 0;
        } else {
            a -= copysign(friction, fabs(s->speed) >= 50 ? s->speed : f);
            s->speed += a * 400000 * dt;
        }
        s->pos += s->speed * dt;
        s->t += dt;
    }
    return !(s->interrupt_at > 0 && s->t >= s->interrupt_at);
}

static struct sim wheel(void) { return (struct sim){.t = 10, .pos = 32535, .sign = 1, .spring_sign = 1}; }

static bool run(struct sim *s, struct measure_result *r, char **text)
{
    const struct measure_io io = {sim_write, s, sim_now, sim_steering, sim_wait, NULL};
    size_t size;
    FILE *out = open_memstream(text, &size);
    bool ok = measure_run(&io, out, r);

    fclose(out);
    return ok;
}

static bool at_rest(const struct sim *s) { return !s->session && !s->level && s->ends[0] == 0 && s->ends[1] == 0 && s->ends[2] == 0; }

int main(void)
{
    struct measure_result r;
    char *text;

    for (int sign = -1; sign <= 1; sign += 2) {
        struct sim s = wheel();

        s.sign = sign;
        CHECK(run(&s, &r, &text));
        CHECK(r.positive_moves == sign);
        CHECK(r.moving_force > 0.05f && r.moving_force < 0.2f);
        CHECK(r.spring_centres && r.hold_ripple < 50 && r.hold_offset * (float)sign > 0);
        CHECK(r.damper_ratio < 0.95f);
        CHECK(r.ends_by_itself);
        CHECK(at_rest(&s));
        free(text);
    }

    struct sim s = wheel();

    s.dead_motor = true; /* no power adapter */
    CHECK(!run(&s, &r, &text) && at_rest(&s));
    CHECK_CONTAINS(text, "power adapter");
    free(text);

    s = wheel();
    s.endless = true; /* ignores the effect length */
    CHECK(run(&s, &r, &text) && !r.ends_by_itself && at_rest(&s));
    CHECK_CONTAINS(text, "DO NOT END");
    free(text);

    s = wheel();
    s.spring_sign = -1; /* the spring pushes away from the centre */
    CHECK(!run(&s, &r, &text) && at_rest(&s));
    CHECK(fabs(s.pos - 32768) < 20000);
    free(text);

    s = wheel();
    s.pos = 50000;
    CHECK(!run(&s, &r, &text) && s.packets == 0);
    CHECK_CONTAINS(text, "straight ahead");
    free(text);

    for (double at = 10.1; at < 25; at += 0.7) {
        s = wheel();
        s.interrupt_at = at;
        run(&s, &r, &text);
        CHECK(at_rest(&s));
        free(text);

        s = wheel();
        s.gone_at = at;
        CHECK(!run(&s, &r, &text) || s.t < at);
        free(text);
    }
    return check_report("measure");
}
