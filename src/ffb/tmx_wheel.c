#include "tmx_wheel.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

enum {
    OP_COMMIT = 0x01,
    OP_ENVELOPE = 0x02,
    OP_CONSTANT = 0x03,
    OP_CONDITION = 0x05,
    OP_SETTING = 0x40,
    OP_PLAY = 0x41,
    OP_SESSION = 0x42,
    OP_GAIN = 0x43,
    TYPE_CONSTANT = 0x00,
    TYPE_SPRING = 0x40,
    TYPE_DAMPER = 0x41,
};

static uint8_t parameter_key(int slot) { return (uint8_t)(slot * 0x1c + 0x0e); }
static uint8_t envelope_key(int slot) { return (uint8_t)(slot * 0x1c + 0x1c); }

static int level_of(float force) { return (int)lroundf(force * (float)TMX_LEVEL_MAX); }

/* Coefficient and saturation of a condition, both scaled so a weak one is weak everywhere. */
static bool condition_in_limits(const uint8_t *p, float cap, int saturation)
{
    const uint8_t max_coefficient = (uint8_t)lroundf(100 * cap), max_saturation = (uint8_t)lroundf((float)saturation * cap);

    return p[3] <= max_coefficient && p[4] == p[3] && !p[5] && !p[6] && !p[7] && !p[8] && p[9] <= max_saturation &&
           p[10] == p[9];
}

/* 270 is 3FFF and 900 is D555 in Thrustmaster's driver; this gives both. */
static int rotation_code(int degrees) { return degrees == 900 ? 0xd555 : (int)((long)degrees * 0xffff / 1080); }

static bool same(const uint8_t *p, size_t len, const uint8_t *want, size_t want_len)
{
    return len == want_len && !memcmp(p, want, len);
}

bool tmx_packet_allowed(const uint8_t *p, size_t len)
{
    static const uint8_t spring_rest[] = {OP_CONDITION, 0x1c, 0, 0, 0, 0, 0, 0, 0, 0x46, 0x54};
    static const uint8_t damper_rest[] = {OP_CONDITION, 0x38, 0, 0, 0, 0, 0, 0, 0, 0x64, 0x64};
    static const uint8_t force_envelope[] = {OP_ENVELOPE, 0x54, 0, 0, 0, 0, 0, 0, 0};
    static const uint8_t type[TMX_SLOT_COUNT] = {TYPE_SPRING, TYPE_DAMPER, TYPE_CONSTANT};

    if (len < 2)
        return false;
    switch (p[0]) {
    case OP_SESSION:
        return len == 2 && (p[1] == 0x04 || p[1] == 0x05 || p[1] == 0x00);
    case OP_SETTING: { /* rotation range; centring strength and flag, only ever to zero */
        const int value = len == 4 ? p[2] | p[3] << 8 : -1;

        if (p[1] == 0x11)
            return value >= rotation_code(TMX_ROTATION_MIN) && value <= rotation_code(T150_ROTATION_MAX);
        return (p[1] == 0x03 || p[1] == 0x04) && value == 0;
    }
    case OP_GAIN:
        return len == 2 && p[1] <= TMX_GAIN_MAX;
    case OP_PLAY:
        return len == 4 && p[1] < TMX_SLOT_COUNT && (p[2] == 0x41 || p[2] == 0x00) && p[3] == 1;
    case OP_ENVELOPE:
        return same(p, len, force_envelope, sizeof force_envelope);
    case OP_CONSTANT:
        return len == 4 && p[1] == parameter_key(TMX_SLOT_FORCE) && !p[2] && abs((int8_t)p[3]) <= level_of(FFB_CAP_FORCE);
    case OP_CONDITION:
        if (same(p, len, spring_rest, sizeof spring_rest) || same(p, len, damper_rest, sizeof damper_rest))
            return true;
        if (len != 11 || p[2])
            return false;
        if (p[1] == parameter_key(TMX_SLOT_SPRING))
            return condition_in_limits(p, FFB_CAP_SPRING, TMX_SPRING_SATURATION);
        return p[1] == parameter_key(TMX_SLOT_DAMPER) &&
               condition_in_limits(p, FFB_CAP_DAMPER, TMX_DAMPER_SATURATION);
    case OP_COMMIT: {
        if (len != 15 || p[1] >= TMX_SLOT_COUNT)
            return false;
        const uint8_t want[15] = {OP_COMMIT, p[1], type[p[1]], 0x40, TMX_EFFECT_MS & 0xff, TMX_EFFECT_MS >> 8, 0, 0, 0,
                                  parameter_key(p[1]), 0, envelope_key(p[1]), 0, 0, 0};

        return same(p, len, want, sizeof want);
    }
    default:
        return false;
    }
}

static bool put(struct tmx_wheel *w, const uint8_t *p, size_t len)
{
    /* The list allows what a T150 can do. A TMX turns less far. */
    if (len == 4 && p[0] == OP_SETTING && p[1] == 0x11 && (p[2] | p[3] << 8) > rotation_code(w->rotation_max))
        return false;
    return tmx_packet_allowed(p, len) && w->write(w->ctx, p, len);
}

#define PUT(w, ...) put(w, (const uint8_t[]){__VA_ARGS__}, sizeof((const uint8_t[]){__VA_ARGS__}))

static bool put_condition(struct tmx_wheel *w, enum tmx_slot slot, float strength, int saturation)
{
    const uint8_t c = (uint8_t)lroundf(100 * strength), s = (uint8_t)lroundf((float)saturation * strength);

    return PUT(w, OP_CONDITION, parameter_key(slot), 0, c, c, 0, 0, 0, 0, s, s);
}

static bool put_force(struct tmx_wheel *w, float force)
{
    const int level = level_of(force) * w->force_sign;

    return PUT(w, OP_CONSTANT, parameter_key(TMX_SLOT_FORCE), 0, (uint8_t)(int8_t)level);
}

static bool put_commit(struct tmx_wheel *w, enum tmx_slot slot, uint8_t type)
{
    return PUT(w, OP_COMMIT, (uint8_t)slot, type, 0x40, TMX_EFFECT_MS & 0xff, TMX_EFFECT_MS >> 8, 0, 0, 0, parameter_key(slot), 0,
               envelope_key(slot), 0, 0, 0);
}

static bool play_all(struct tmx_wheel *w, double now)
{
    for (int s = 0; s < TMX_SLOT_COUNT; s++)
        if (!PUT(w, OP_PLAY, (uint8_t)s, 0x41, 1))
            return false;
    w->last_play = now;
    return true;
}

void tmx_wheel_init(struct tmx_wheel *w, tmx_write write, void *ctx, int force_sign)
{
    *w = (struct tmx_wheel){.write = write, .ctx = ctx, .force_sign = force_sign < 0 ? -1 : 1, .rotation_max = TMX_ROTATION_MAX};
}

bool tmx_wheel_release(struct tmx_wheel *w) { return PUT(w, OP_SETTING, 0x03, 0, 0); }

bool tmx_wheel_rotation(struct tmx_wheel *w, int degrees)
{
    const int d = degrees < TMX_ROTATION_MIN ? TMX_ROTATION_MIN : degrees > w->rotation_max ? w->rotation_max : degrees;
    const int code = rotation_code(d);

    return PUT(w, OP_SETTING, 0x11, (uint8_t)code, (uint8_t)(code >> 8));
}

bool tmx_wheel_start(struct tmx_wheel *w, double now, uint8_t gain)
{
    bool ok = tmx_wheel_stop(w); /* an earlier program may have died with effects playing */

    ok = ok && PUT(w, OP_SETTING, 0x04, 0, 0) && PUT(w, OP_SESSION, 0x04) && PUT(w, OP_GAIN, gain);
    ok = ok && put_condition(w, TMX_SLOT_SPRING, 0, TMX_SPRING_SATURATION) &&
         PUT(w, OP_CONDITION, envelope_key(TMX_SLOT_SPRING), 0, 0, 0, 0, 0, 0, 0, 0x46, 0x54) &&
         put_commit(w, TMX_SLOT_SPRING, TYPE_SPRING);
    ok = ok && put_condition(w, TMX_SLOT_DAMPER, 0, TMX_DAMPER_SATURATION) &&
         PUT(w, OP_CONDITION, envelope_key(TMX_SLOT_DAMPER), 0, 0, 0, 0, 0, 0, 0, 0x64, 0x64) &&
         put_commit(w, TMX_SLOT_DAMPER, TYPE_DAMPER);
    ok = ok && PUT(w, OP_ENVELOPE, envelope_key(TMX_SLOT_FORCE), 0, 0, 0, 0, 0, 0, 0) && put_force(w, 0) &&
         put_commit(w, TMX_SLOT_FORCE, TYPE_CONSTANT);
    ok = ok && play_all(w, now);
    w->sent = (struct ffb_command){0};
    w->active = ok;
    if (!ok)
        tmx_wheel_stop(w);
    return ok;
}

bool tmx_wheel_apply(struct tmx_wheel *w, double now, struct ffb_command c)
{
    bool ok = w->active;

    c = ffb_command_clamp(c);
    if (ok && c.spring != w->sent.spring)
        ok = put_condition(w, TMX_SLOT_SPRING, c.spring, TMX_SPRING_SATURATION);
    if (ok && c.damper != w->sent.damper)
        ok = put_condition(w, TMX_SLOT_DAMPER, c.damper, TMX_DAMPER_SATURATION);
    if (ok && level_of(c.force) != level_of(w->sent.force))
        ok = put_force(w, c.force);
    if (ok)
        w->sent = c;
    if (ok && !(now >= w->last_play && now - w->last_play < (double)TMX_REPLAY_MS / 1000))
        ok = play_all(w, now);
    return ok;
}

bool tmx_wheel_stop(struct tmx_wheel *w)
{
    bool ok = true;

    w->active = false;
    ok &= put_force(w, 0);
    for (int s = 0; s < TMX_SLOT_COUNT; s++)
        ok &= PUT(w, OP_PLAY, (uint8_t)s, 0x00, 1);
    ok &= tmx_wheel_release(w); /* before closing, or the wheel turns its own spring back on */
    ok &= PUT(w, OP_SESSION, 0x05);
    ok &= PUT(w, OP_SESSION, 0x05);
    ok &= PUT(w, OP_SESSION, 0x00);
    return ok;
}
