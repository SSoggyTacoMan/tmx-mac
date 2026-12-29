#include <math.h>
#include <stdlib.h>

#include "check.h"
#include "ffb_gate.h"
#include "ffb_model.h"
#include "ffb_settings.h"

static const float DT = 1.0f / 60;

static struct ffb_input driving(float speed)
{
    return (struct ffb_input){.dt = DT, .speed = speed, .on_ground = {true, true}};
}

static struct ffb_command settle(const struct ffb_config *cfg, struct ffb_input in)
{
    struct ffb_state st;
    struct ffb_command c = {0};

    ffb_model_reset(&st);
    for (int i = 0; i < 120; i++)
        c = ffb_model_step(cfg, &st, &in);
    return c;
}

static void test_speed(void)
{
    const struct ffb_config cfg = ffb_config_default();
    float spring = -1, damper = 1;

    for (float v = 0; v <= 40; v += 1) {
        struct ffb_command c = settle(&cfg, driving(v));

        CHECK(c.spring > spring && c.damper < damper);
        CHECK(c.force == 0);
        spring = c.spring;
        damper = c.damper;
    }
    CHECK_NEAR(settle(&cfg, driving(0)).spring, cfg.spring_standstill, 1e-6);
    CHECK_NEAR(settle(&cfg, driving(0)).damper, cfg.damper_standstill, 1e-6);
    CHECK_NEAR(settle(&cfg, driving(40)).spring, cfg.spring_fast, 0.02);
    CHECK(settle(&cfg, driving(-5)).spring == settle(&cfg, driving(5)).spring);
}

static void test_cornering(void)
{
    const struct ffb_config cfg = ffb_config_default();
    struct ffb_input in = driving(15);

    /* left turn: steering positive, acceleration to the left, push to the right */
    in.steering = 0.2f;
    in.lateral_accel = -3;
    CHECK_NEAR(settle(&cfg, in).force, 3 * cfg.lateral_gain, 1e-5);
    in.steering = -0.2f;
    in.lateral_accel = 3;
    CHECK_NEAR(settle(&cfg, in).force, -3 * cfg.lateral_gain, 1e-5);
    /* a sign that would pull further into the turn is dropped */
    in.steering = 0.2f;
    CHECK(settle(&cfg, in).force == 0);
    in.lateral_accel = -100;
    CHECK_NEAR(settle(&cfg, in).force, cfg.force_limit, 1e-6);
}

static void test_bumps(void)
{
    struct ffb_config cfg = ffb_config_default();
    struct ffb_state st;
    struct ffb_input in = driving(15);

    cfg.slew_per_s = 1000;
    ffb_model_reset(&st);
    in.deflection[0] = in.deflection[1] = 0.05f;
    CHECK(ffb_model_step(&cfg, &st, &in).force == 0); /* first sample has no history */
    in.deflection[0] += 0.01f;
    CHECK(ffb_model_step(&cfg, &st, &in).force < -0.05f); /* left wheel hit: tug left */
    CHECK(ffb_model_step(&cfg, &st, &in).force == 0);     /* over */
    in.deflection[1] += 0.01f;
    CHECK(ffb_model_step(&cfg, &st, &in).force > 0.05f);
    in.deflection[0] += 0.01f;
    in.deflection[1] += 0.01f;
    CHECK(ffb_model_step(&cfg, &st, &in).force == 0); /* both sides alike */
    in.deflection[0] += 0.5f * cfg.bump_deadzone * DT;
    CHECK(ffb_model_step(&cfg, &st, &in).force == 0); /* inside the dead zone */
    in.deflection[0] += 0.01f;
    in.on_ground[0] = false;
    CHECK(ffb_model_step(&cfg, &st, &in).force == 0);
    in.on_ground[0] = true;
    in.deflection[0] += 0.3f;
    in.dt = 0.5f; /* stall or teleport */
    CHECK(ffb_model_step(&cfg, &st, &in).force == 0);
}

static void test_slew_and_time(void)
{
    const struct ffb_config cfg = ffb_config_default();
    struct ffb_state st;
    struct ffb_input in = driving(15);
    float last = 0;

    ffb_model_reset(&st);
    in.steering = 0.5f;
    in.lateral_accel = -100;
    for (int i = 0; i < 30; i++) {
        float f = ffb_model_step(&cfg, &st, &in).force;

        CHECK(f - last <= cfg.slew_per_s * DT + 1e-6f);
        last = f;
    }
    CHECK_NEAR(last, cfg.force_limit, 1e-6);
    in.dt = 0; /* same physics step drawn twice: hold */
    in.lateral_accel = 0;
    CHECK(ffb_model_step(&cfg, &st, &in).force == last);
    in.dt = 100; /* the allowance for a long gap is capped */
    in.lateral_accel = 100;
    in.steering = -0.5f;
    CHECK(ffb_model_step(&cfg, &st, &in).force >= last - cfg.slew_per_s * 0.1f - 1e-6f);
}

static void test_bad_input_and_config(void)
{
    const struct ffb_config cfg = ffb_config_default();
    struct ffb_input in = driving(15);
    float *const values[] = {&in.dt, &in.speed, &in.steering, &in.lateral_accel, &in.deflection[0], &in.deflection[1]};
    const float bad[] = {NAN, INFINITY, -INFINITY};

    in.steering = 0.5f;
    in.lateral_accel = -5;
    for (int i = 0; i < 6; i++)
        for (int k = 0; k < 3; k++) {
            struct ffb_state st;
            float good = *values[i];

            ffb_model_reset(&st);
            for (int n = 0; n < 20; n++)
                ffb_model_step(&cfg, &st, &in);
            CHECK(st.last.force > 0);
            *values[i] = bad[k];
            struct ffb_command c = ffb_model_step(&cfg, &st, &in);

            CHECK(c.spring == 0 && c.damper == 0 && c.force == 0 && !st.have_deflection);
            *values[i] = good;
        }

    /* absurd settings and random input never leave the hard limits */
    const struct ffb_config wild = {50, 90, -5, 70, 0, 1e6f, 1e6f, -1, 1e6f, 1e9f};
    struct ffb_state st;

    srand(1);
    ffb_model_reset(&st);
    for (int i = 0; i < 20000; i++) {
        struct ffb_input r = {.on_ground = {rand() & 1, rand() & 1}};

        r.dt = (float)(rand() % 200) / 1000;
        r.speed = (float)(rand() % 2000 - 1000);
        r.steering = (float)(rand() % 200 - 100) / 100;
        r.lateral_accel = (float)(rand() % 2000 - 1000);
        r.deflection[0] = (float)(rand() % 100) / 100;
        r.deflection[1] = (float)(rand() % 100) / 100;
        struct ffb_command c = ffb_model_step(&wild, &st, &r);

        CHECK(c.spring >= 0 && c.spring <= FFB_CAP_SPRING);
        CHECK(c.damper >= 0 && c.damper <= FFB_CAP_DAMPER);
        CHECK(fabsf(c.force) <= FFB_CAP_FORCE);
    }
}

struct recorder {
    int calls;
    struct ffb_command last;
};

static void record(void *ctx, struct ffb_command c)
{
    struct recorder *r = ctx;

    r->calls++;
    r->last = c;
}

static bool is_zero(struct ffb_command c) { return c.spring == 0 && c.damper == 0 && c.force == 0; }

static void test_gate(void)
{
    const struct ffb_command strong = {5, 5, -5};
    struct recorder r = {0};
    struct ffb_gate g;

    ffb_gate_init(&g, record, &r);
    ffb_gate_tick(&g, 10);
    CHECK(r.calls == 0); /* nothing to stop yet */
    ffb_gate_submit(&g, 10, strong);
    CHECK(r.last.spring == FFB_CAP_SPRING && r.last.damper == FFB_CAP_DAMPER && r.last.force == -FFB_CAP_FORCE);
    ffb_gate_tick(&g, 10.2);
    CHECK(r.calls == 1);
    ffb_gate_tick(&g, 10.3);
    CHECK(r.calls == 2 && is_zero(r.last));
    ffb_gate_tick(&g, 20);
    CHECK(r.calls == 2);

    ffb_gate_submit(&g, 20, strong);
    ffb_gate_tick(&g, 19); /* clock went backwards */
    CHECK(is_zero(r.last));
    ffb_gate_submit(&g, 20, strong);
    ffb_gate_tick(&g, NAN);
    CHECK(is_zero(r.last));

    ffb_gate_submit(&g, 21, (struct ffb_command){0.1f, 0.1f, NAN});
    CHECK(is_zero(r.last));

    int before = r.calls;
    ffb_gate_stop(&g);
    ffb_gate_stop(&g);
    CHECK(r.calls == before + 2 && is_zero(r.last));
}

static void test_settings(void)
{
    const struct ffb_settings d = ffb_settings_default();
    struct ffb_settings s = d;
    char text[8192];

    CHECK(ffb_settings_format(&d, text, sizeof text));
    s.strength = 0;
    s.config.bump_gain = 9;
    CHECK(ffb_settings_parse(&s, text) == 0 && !memcmp(&s, &d, sizeof d)); /* round trip */
    CHECK(!ffb_settings_format(&d, text, 100));

    CHECK(ffb_settings_parse(&s, "\n# note\n  strength=0.5 # half\r\nspring_fast = 0.1") == 0);
    CHECK_NEAR(s.strength, 0.5, 1e-6);
    CHECK_NEAR(s.config.spring_fast, 0.1, 1e-6);
    static const char *const bad[] = {"strength = 2", "strength = -1", "strength = nan", "strength", "= 1", "speed = 1",
                                      "strength = 0.5 0.6", "strength = abc", "spring_fast = inf",
                                      "button14 = horn", "wheel_centre = 21", "wheel_centre = -21", "gas_pressed = -1", "steering_softness = 1.1", "brake_softness = 2", "button1 = Horn", "button1 = a_name_too_long_for_it", "button1 ="};

    for (size_t i = 0; i < sizeof bad / sizeof *bad; i++) {
        s = d;
        CHECK(ffb_settings_parse(&s, bad[i]) == 1 && !memcmp(&s, &d, sizeof d));
    }
    s = d;
    CHECK(ffb_settings_parse(&s, "button13 = horn\ndpad_up = none") == 0);
    for (float soft = 0; soft <= 1; soft += 0.25f) {
        CHECK_NEAR(ffb_soften(1, soft), 1, 1e-6);
        CHECK_NEAR(ffb_soften(-1, soft), -1, 1e-6);
        CHECK_NEAR(ffb_soften(0, soft), 0, 1e-6);
        for (float x = -1; x < 1; x += 0.01f) /* turning further never steers less */
            CHECK(ffb_soften(x + 0.01f, soft) >= ffb_soften(x, soft));
    }
    CHECK(ffb_settings_parse(&s, "wheel_centre = -3.5\ngas_pressed = 90") == 0 && s.wheel_centre == -3.5f && s.gas_pressed == 90);
    s = d;
    ffb_settings_parse(&s, "button13 = horn\ndpad_up = none");

    CHECK_NEAR(ffb_wheel_position(0, 0, 900), -1, 1e-6);
    CHECK_NEAR(ffb_wheel_position(65535, 0, 900), 1, 1e-6);
    for (float centre = -20; centre <= 20; centre += 2.5f) { /* straight is 0, and both ends stay where they are */
        for (float rotation = 270; rotation <= 900; rotation += 90) {
            const unsigned straight = (unsigned)lroundf((centre / (rotation / 2) + 1) * 32767.5f);
            float last = -2;

            CHECK_NEAR(ffb_wheel_position(straight, centre, rotation), 0, 1e-3);
            CHECK_NEAR(ffb_wheel_position(0, centre, rotation), -1, 1e-5);
            CHECK_NEAR(ffb_wheel_position(65535, centre, rotation), 1, 1e-5);
            for (unsigned raw = 0; raw < 65536; raw += 1024) {
                CHECK(ffb_wheel_position(raw, centre, rotation) > last);
                last = ffb_wheel_position(raw, centre, rotation);
            }
        }
    }
    CHECK_NEAR(ffb_pedal_position(1023, 1023, 0), 0, 1e-6);
    CHECK_NEAR(ffb_pedal_position(0, 1023, 0), 1, 1e-6);
    CHECK_NEAR(ffb_pedal_position(512, 1023, 0), 0.5, 0.01);
    CHECK_NEAR(ffb_pedal_position(980, 990, 120), 0, 1e-6); /* a worn pedal: trembles at rest, never gets to the end */
    CHECK_NEAR(ffb_pedal_position(130, 990, 120), 1, 1e-6);
    CHECK_NEAR(ffb_pedal_position(512, 500, 510), 0.5, 0.01); /* nonsense is ignored */
    CHECK_NEAR(ffb_pedal_position(512, NAN, 0), 0.5, 0.01);
    CHECK(!strcmp(s.action[12], "horn") && !*s.action[13] && !strcmp(s.action[0], "geardown"));
    s = d;
    CHECK(ffb_settings_parse(&s, "x\nstrength = 0.25\ny") == 1 && s.strength == 0.25f);
}

int main(void)
{
    test_settings();
    test_speed();
    test_cornering();
    test_bumps();
    test_slew_and_time();
    test_bad_input_and_config();
    test_gate();
    return check_report("ffb");
}
