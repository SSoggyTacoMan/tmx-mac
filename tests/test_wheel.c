/* Checks every byte the force-feedback session would send, without a wheel. */
#include <stdlib.h>

#include "check.h"
#include "hex.h"
#include "tmx_wheel.h"

static struct {
    uint8_t p[4096][TMX_PACKET_MAX];
    size_t len[4096];
    int n, fail_after;
} rec;

static bool record(void *ctx, const uint8_t *p, size_t len)
{
    (void)ctx;
    CHECK(tmx_packet_allowed(p, len));
    if (rec.fail_after >= 0 && rec.n >= rec.fail_after)
        return false;
    memcpy(rec.p[rec.n], p, len);
    rec.len[rec.n++] = len;
    return true;
}

static void clear(void)
{
    rec.n = 0;
    rec.fail_after = -1;
}

static void expect(int i, const char *hex)
{
    uint8_t want[32];
    size_t n;

    CHECK(hex_parse(hex, want, sizeof want, &n));
    CHECK(i < rec.n && rec.len[i] == n && !memcmp(rec.p[i], want, n));
    if (i < rec.n && (rec.len[i] != n || memcmp(rec.p[i], want, n))) {
        fprintf(stderr, "  packet %d: wanted %s, got", i, hex);
        for (size_t k = 0; k < rec.len[i]; k++)
            fprintf(stderr, " %02x", rec.p[i][k]);
        fprintf(stderr, "\n");
    }
}

static struct tmx_wheel started(int sign)
{
    struct tmx_wheel w;

    clear();
    tmx_wheel_init(&w, record, NULL, sign);
    CHECK(tmx_wheel_start(&w, 100, 0x20));
    return w;
}

/*
 * Layouts taken from Thrustmaster's Windows driver talking to a T150, whose
 * report descriptor is identical to the TMX's (captures in the git history of
 * github.com/scarburato/t150_driver, before commit 7c1f80e): slot 0 spring and
 * damper, slot 2 constant. Only strength and length differ from those.
 */
static void test_start(void)
{
    static const char *const want[] = {
        "03 46 00 00", "41 00 00 01", "41 01 00 01", "41 02 00 01", "40 03 00 00", "42 05", "42 05", "42 00",
        "40 04 00 00", "42 04", "43 20",
        "05 0e 00 00 00 00 00 00 00 00 00", "05 1c 00 00 00 00 00 00 00 46 54",
        "01 00 40 40 e8 03 00 00 00 0e 00 1c 00 00 00",
        "05 2a 00 00 00 00 00 00 00 00 00", "05 38 00 00 00 00 00 00 00 64 64",
        "01 01 41 40 e8 03 00 00 00 2a 00 38 00 00 00",
        "02 54 00 00 00 00 00 00 00", "03 46 00 00", "01 02 00 40 e8 03 00 00 00 46 00 54 00 00 00",
        "41 00 41 01", "41 01 41 01", "41 02 41 01",
    };
    const int n = sizeof want / sizeof *want;

    started(1);
    CHECK(rec.n == n);
    for (int i = 0; i < n; i++)
        expect(i, want[i]);
}

static void test_apply(void)
{
    struct tmx_wheel w = started(1);

    clear();
    CHECK(tmx_wheel_apply(&w, 100.1, (struct ffb_command){0.5f, 0.3f, 0.25f}));
    CHECK(rec.n == 3);
    expect(0, "05 0e 00 32 32 00 00 00 00 2a 2a");
    expect(1, "05 2a 00 1e 1e 00 00 00 00 1e 1e");
    expect(2, "03 46 00 10");
    clear();
    CHECK(tmx_wheel_apply(&w, 100.2, (struct ffb_command){0.5f, 0.3f, 0.25f}) && rec.n == 0);
    CHECK(tmx_wheel_apply(&w, 100.45, (struct ffb_command){0.5f, 0.3f, 0.25f}) && rec.n == 3);
    expect(0, "41 00 41 01");
    clear();
    CHECK(tmx_wheel_apply(&w, 100.5, (struct ffb_command){9, 9, -9})); /* hard limits */
    expect(0, "05 0e 00 3c 3c 00 00 00 00 32 32");
    expect(1, "05 2a 00 3c 3c 00 00 00 00 3c 3c");
    expect(2, "03 46 00 ed"); /* -19 of 64 */

    w = started(-1);
    clear();
    CHECK(tmx_wheel_apply(&w, 100.1, (struct ffb_command){0, 0, 0.25f}) && rec.n == 1);
    expect(0, "03 46 00 f0");
    clear();
    CHECK(tmx_wheel_apply(&w, NAN, (struct ffb_command){NAN, 0, 0}));
    expect(0, "03 46 00 00");
}

static void test_stop_and_failures(void)
{
    struct tmx_wheel w = started(1);

    tmx_wheel_apply(&w, 100.1, (struct ffb_command){0.5f, 0.3f, 0.2f});
    clear();
    CHECK(tmx_wheel_stop(&w) && rec.n == 8 && !w.active);
    expect(0, "03 46 00 00");
    expect(4, "40 03 00 00");
    expect(7, "42 00");
    clear();
    CHECK(!tmx_wheel_apply(&w, 101, (struct ffb_command){0.5f, 0, 0}) && rec.n == 0); /* no session, no force */

    for (int k = 0; k < 23; k++) { /* wheel unplugged at any point of the start */
        clear();
        rec.fail_after = k;
        CHECK(!tmx_wheel_start(&w, 1, 0x20) && !w.active);
    }
}

static void test_allow_list(void)
{
    static const char *const refused[] = {
        "42", "42 01", "42 04 00", "40 03 0d 00", "40 04 01 00", "40 11 fe 3f", "40 11 55 d5 00", "43 81", "43 80 00",
        "0a 04 90 03 00 00 00 00", "41 03 41 01", "41 00 41 02", "03 46 00 14", "03 46 00 ec", "03 0e 00 10",
        "02 54 00 e8 03 02 e8 03 01", "04 46 00 10 00 00 64 00",
        "05 0e 00 64 64 00 00 00 00 54 54", "05 0e 00 9c 9c 00 00 00 00 10 10", "05 0e 00 10 10 00 00 00 00 33 33",
        "05 0e 00 10 20 00 00 00 00 10 10", "05 0e 00 10 10 f4 01 00 00 10 10",
        "01 02 00 40 ff ff 00 00 00 46 00 54 00 00 00", /* endless effect */
        "01 02 00 40 e8 03 00 00 00 46 00 54 00 64 00", "01 03 00 40 e8 03 00 00 00 62 00 70 00 00 00",
        "01 02 22 40 e8 03 00 00 00 46 00 54 00 00 00", "53 01", "00 00",
    };
    uint8_t b[32];
    size_t n;

    for (size_t i = 0; i < sizeof refused / sizeof *refused; i++) {
        CHECK(hex_parse(refused[i], b, sizeof b, &n));
        CHECK(!tmx_packet_allowed(b, n));
        if (tmx_packet_allowed(b, n))
            fprintf(stderr, "  should be refused: %s\n", refused[i]);
    }
    CHECK(!tmx_packet_allowed(b, 0));
}

static void test_rotation(void)
{
    static const struct { int degrees; const char *packet; } cases[] = {
        {900, "40 11 55 d5"}, {270, "40 11 ff 3f"}, {360, "40 11 55 55"}, {1080, "40 11 55 d5"}, {0, "40 11 ff 3f"},
    };
    struct tmx_wheel w = started(1);

    for (size_t i = 0; i < sizeof cases / sizeof *cases; i++) {
        clear();
        CHECK(tmx_wheel_rotation(&w, cases[i].degrees) && rec.n == 1);
        expect(0, cases[i].packet);
    }
    w.rotation_max = T150_ROTATION_MAX;
    clear();
    CHECK(tmx_wheel_rotation(&w, 1080) && tmx_wheel_rotation(&w, 2000));
    expect(0, "40 11 ff ff");
    expect(1, "40 11 ff ff");
    clear();
    for (int d = 270; d <= 1080; d++) /* record() checks each one against the allow list */
        CHECK(tmx_wheel_rotation(&w, d));
}

static void test_random_commands(void)
{
    struct tmx_wheel w = started(1);
    double t = 100;

    srand(2);
    for (int i = 0; i < 20000; i++) { /* record() checks each packet against the allow list */
        t += (rand() % 100) / 1000.0;
        if (rec.n > 4000)
            clear();
        CHECK(tmx_wheel_apply(&w, t, (struct ffb_command){(float)(rand() % 400 - 100) / 100, (float)(rand() % 400 - 100) / 100,
                                                          (float)(rand() % 400 - 200) / 100}));
    }
}

int main(void)
{
    test_start();
    test_apply();
    test_stop_and_failures();
    test_allow_list();
    test_rotation();
    test_random_commands();
    return check_report("wheel");
}
