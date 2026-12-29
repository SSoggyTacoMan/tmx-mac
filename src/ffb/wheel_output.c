#include "wheel_output.h"

#include <pthread.h>
#include <time.h>
#include <unistd.h>

#include "ffb_gate.h"
#include "tmx_hid.h"
#include "tmx_wheel.h"
#include "wheel_lock.h"

enum { PERIOD_US = 8000, SEARCH_EVERY_S = 2 };

static struct {
    pthread_t thread;
    pthread_mutex_t lock; /* guards everything below */
    struct ffb_gate gate;
    struct ffb_command target;
    struct tmx_input input;
    int rotation;
    bool quit, connected, have_input;
    int users; /* only touched by the caller thread */
} out = {.lock = PTHREAD_MUTEX_INITIALIZER, .rotation = TMX_ROTATION_MAX};

static double now(void) { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) * 1e-9; }

static void set_target(void *ctx, struct ffb_command c)
{
    (void)ctx;
    out.target = c;
}

/* What the wheel should do at this moment. Returns false when it is time to end. */
static bool next_target(struct ffb_command *c, int *rotation, bool connected)
{
    pthread_mutex_lock(&out.lock);
    ffb_gate_tick(&out.gate, now());
    *c = out.target;
    *rotation = out.rotation;
    out.connected = connected;
    out.have_input = out.have_input && connected;
    const bool go_on = !out.quit;

    pthread_mutex_unlock(&out.lock);
    return go_on;
}

static void on_report(void *ctx, const uint8_t *report, size_t len)
{
    struct tmx_input in;

    (void)ctx;
    if (tmx_report_decode(report, len, &in) != TMX_REPORT_OK)
        return;
    pthread_mutex_lock(&out.lock);
    out.input = in;
    out.have_input = true;
    pthread_mutex_unlock(&out.lock);
}

static void disconnect_wheel(struct tmx_hid *hid)
{
    tmx_hid_close(hid);
    wheel_lock_release();
}

static struct tmx_hid *connect_wheel(struct tmx_wheel *wheel)
{
    struct tmx_hid *hid = wheel_lock_take() ? tmx_hid_open() : NULL;
    uint8_t report[64];

    if (!hid) {
        wheel_lock_release();
        return NULL;
    }
    tmx_wheel_init(wheel, tmx_hid_write, hid, TMX_FORCE_SIGN);
    wheel->rotation_max = tmx_hid_rotation_max(hid);
    if (!tmx_wheel_start(wheel, now(), TMX_GAIN_MAX)) {
        disconnect_wheel(hid);
        return NULL;
    }
    tmx_hid_listen(hid, on_report, NULL);
    on_report(NULL, report, tmx_hid_read_now(hid, report, sizeof report)); /* it only reports changes */
    return hid;
}

static void *worker(void *arg)
{
    struct tmx_hid *hid = NULL;
    struct tmx_wheel wheel;
    struct ffb_command c;
    double next_search = 0;
    int rotation, rotation_sent = 0;

    (void)arg;
    while (next_target(&c, &rotation, hid != NULL)) {
        if (!hid && now() >= next_search) {
            next_search = now() + (double)SEARCH_EVERY_S;
            hid = connect_wheel(&wheel);
            rotation_sent = 0;
        } else if (hid && (tmx_hid_gone(hid) || !tmx_wheel_apply(&wheel, now(), c))) {
            tmx_wheel_stop(&wheel);
            disconnect_wheel(hid);
            hid = NULL;
        }
        if (hid && rotation != rotation_sent && tmx_wheel_rotation(&wheel, rotation))
            rotation_sent = rotation;
        if (CFRunLoopRunInMode(kCFRunLoopDefaultMode, (double)PERIOD_US * 1e-6, false) == kCFRunLoopRunFinished)
            usleep(PERIOD_US);
    }
    if (hid) {
        tmx_wheel_stop(&wheel);
        disconnect_wheel(hid);
    }
    return NULL;
}

bool wheel_output_start(void)
{
    if (out.users) {
        out.users++;
        return true;
    }
    ffb_gate_init(&out.gate, set_target, NULL);
    out.target = (struct ffb_command){0};
    out.quit = out.connected = out.have_input = false;
    out.users = pthread_create(&out.thread, NULL, worker, NULL) == 0;
    return out.users;
}

void wheel_output_set_rotation(int degrees)
{
    pthread_mutex_lock(&out.lock);
    out.rotation = degrees;
    pthread_mutex_unlock(&out.lock);
}

void wheel_output_submit(struct ffb_command c)
{
    pthread_mutex_lock(&out.lock);
    ffb_gate_submit(&out.gate, now(), c);
    pthread_mutex_unlock(&out.lock);
}

void wheel_output_zero(void)
{
    pthread_mutex_lock(&out.lock);
    ffb_gate_stop(&out.gate);
    pthread_mutex_unlock(&out.lock);
}

bool wheel_output_connected(void)
{
    pthread_mutex_lock(&out.lock);
    const bool c = out.connected;

    pthread_mutex_unlock(&out.lock);
    return c;
}

bool wheel_output_input(struct tmx_input *in)
{
    pthread_mutex_lock(&out.lock);
    const bool have = out.have_input;

    if (have)
        *in = out.input;
    pthread_mutex_unlock(&out.lock);
    return have;
}

void wheel_output_stop(void)
{
    if (!out.users || --out.users)
        return;
    pthread_mutex_lock(&out.lock);
    out.quit = true;
    pthread_mutex_unlock(&out.lock);
    pthread_join(out.thread, NULL);
    out.connected = out.have_input = false;
}
