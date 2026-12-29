/*
 * Replaces src/ffb/tmx_hid.c in tests, so they can never reach a real wheel.
 * Records packets; tests look the functions below up by name.
 */
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include "tmx_hid.h"
#include "tmx_wheel.h"

/* One per open, as with the real wheel: several readers must not take over each other's callback. */
struct tmx_hid {
    tmx_hid_report listener;
    void *listener_ctx;
    int delivered; /* the report it saw last */
};

_Atomic int fake_present = 1, fake_opens, fake_closes, fake_packets, fake_bad, fake_spring, fake_level, fake_session,
    fake_rotation, fake_control; /* which of the reports below the wheel is in */

static const uint8_t reports[][15] = {
    {7, 0x17, 0x7f, 0xff, 3, 0xff, 3, 0xff, 3, 0, 0, 0, 0, 0, 0x0f},    /* at rest */
    {7, 0xff, 0xff, 0xff, 3, 0, 0, 0xff, 3, 0, 0, 2, 0, 0, 2},          /* full right, gas, right paddle, d-pad right */
    {7, 0, 0, 0, 0, 0xff, 3, 0xff, 3, 0, 0, 0x10, 0, 0, 0x0f},          /* full left, brake, A */
    {7, 0x99, 0x99, 0xff, 3, 0xff, 3, 0xff, 3, 0, 0, 0, 0, 0, 0x0f},    /* 90 degrees right */
    {7, 0xff, 0x7f, 0, 2, 0, 2, 0xff, 3, 0, 0, 0, 0, 0, 0x0f},          /* both pedals half way */
};

__attribute__((visibility("default"))) int fake_get(const char *what, int set)
{
    static const struct { const char *name; _Atomic int *value; } all[] = {
        {"present", &fake_present}, {"opens", &fake_opens},   {"closes", &fake_closes}, {"packets", &fake_packets},
        {"bad", &fake_bad},         {"spring", &fake_spring}, {"level", &fake_level},   {"session", &fake_session},
        {"control", &fake_control},
        {"rotation", &fake_rotation},
    };

    for (size_t i = 0; i < sizeof all / sizeof *all; i++)
        if (!strcmp(all[i].name, what)) {
            if (set >= 0)
                *all[i].value = set;
            return *all[i].value;
        }
    return -1000;
}

struct tmx_hid *tmx_hid_open(void)
{
    /* The command line tools cannot call fake_get, so they are told this way. */
    if (!fake_present || getenv("FAKE_NO_WHEEL"))
        return NULL;
    struct tmx_hid *h = calloc(1, sizeof *h);

    if (!h)
        return NULL;
    h->delivered = -1;
    fake_opens++;
    return h;
}

void tmx_hid_close(struct tmx_hid *h)
{
    free(h);
    fake_closes++;
}

size_t tmx_hid_read_now(struct tmx_hid *h, uint8_t *buf, size_t cap)
{
    (void)cap;
    h->delivered = fake_control;
    memcpy(buf, reports[h->delivered], sizeof reports[0]);
    return sizeof reports[0];
}

void tmx_hid_listen(struct tmx_hid *h, tmx_hid_report cb, void *ctx)
{
    h->listener = cb;
    h->listener_ctx = ctx;
}

/* Asked once per loop of the worker thread, so this is also where reports arrive. */
bool tmx_hid_gone(const struct tmx_hid *h)
{
    struct tmx_hid *self = (struct tmx_hid *)h;
    const int now = fake_control;

    if (self->listener && self->delivered != now) {
        self->delivered = now;
        self->listener(self->listener_ctx, reports[now], sizeof reports[0]);
    }
    return !fake_present;
}

bool tmx_hid_write(void *h, const uint8_t *p, size_t len)
{
    (void)h;
    if (!fake_present)
        return false;
    fake_packets++;
    if (!tmx_packet_allowed(p, len))
        fake_bad++;
    if (p[0] == 0x42 && p[1] != 0x05)
        fake_session = p[1] == 0x04;
    if (p[0] == 0x40 && p[1] == 0x11)
        fake_rotation = p[2] | p[3] << 8;
    if (p[0] == 0x05 && p[1] == 0x0e)
        fake_spring = p[3];
    if (p[0] == 0x03)
        fake_level = (int8_t)p[3];
    return true;
}

int tmx_hid_rotation_max(const struct tmx_hid *h)
{
    (void)h;
    return 900;
}
