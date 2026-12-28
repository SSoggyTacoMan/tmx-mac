/*
 * tmx-ffb - try the TMX's force feedback outside the game.
 *
 * Shows its plan and sends nothing unless --confirm is given.
 */
#include <errno.h>
#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#include "measure.h"
#include "tmx_hid.h"
#include "tmx_report.h"

static volatile sig_atomic_t stop_requested;

static void on_signal(int sig)
{
    (void)sig;
    stop_requested = 1;
}

struct link {
    struct tmx_hid *hid;
    int steering;
};

static bool print_packet(void *ctx, const uint8_t *p, size_t len)
{
    (void)ctx;
    printf("  ");
    for (size_t i = 0; i < len; i++)
        printf(" %02x", p[i]);
    printf("\n");
    return true;
}

static bool link_write(void *ctx, const uint8_t *p, size_t len) { return tmx_hid_write(((struct link *)ctx)->hid, p, len); }

static double link_now(void *ctx)
{
    (void)ctx;
    return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) * 1e-9;
}

static void on_report(void *ctx, const uint8_t *report, size_t len)
{
    struct tmx_input in;

    if (tmx_report_decode(report, len, &in) == TMX_REPORT_OK)
        ((struct link *)ctx)->steering = in.steering;
}

static int link_steering(void *ctx)
{
    const struct link *l = ctx;

    return tmx_hid_gone(l->hid) ? -1 : l->steering;
}

static bool link_wait(void *ctx, unsigned ms)
{
    const double end = link_now(ctx) + ms / 1000.0;

    for (double left = ms / 1000.0; left > 0 && !stop_requested; left = end - link_now(ctx))
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, left, false);
    return !stop_requested;
}

static void show_plan(const char *command)
{
    struct tmx_wheel w;

    tmx_wheel_init(&w, print_packet, NULL, 1);
    if (!strcmp(command, "release")) {
        printf("Switches the wheel's own centring spring off, so it turns freely:\n");
        tmx_wheel_release(&w);
        return;
    }
    if (!strcmp(command, "stop")) {
        printf("Ends all effects and leaves the wheel loose:\n");
        tmx_wheel_stop(&w);
        return;
    }
    printf("THE WHEEL WILL TURN BY ITSELF, up to about a third of a turn. Hands off.\n"
           "Clean up, then start three effects at zero strength:\n");
    tmx_wheel_start(&w, 0, TMX_GAIN_MAX);
    printf("Then only these, with changing strength (shown: the strongest this program can send):\n");
    tmx_wheel_apply(&w, 1, (struct ffb_command){1, 1, 1});
    printf("At the end, always:\n");
    tmx_wheel_stop(&w);
}

int main(int argc, char **argv)
{
    const char *command = argc > 1 ? argv[1] : "";
    FILE *trace = NULL;
    bool confirm = false, usage = strcmp(command, "release") && strcmp(command, "stop") && strcmp(command, "measure");

    for (int i = 2; i < argc && !usage; i++) {
        if (!strcmp(argv[i], "--confirm")) {
            confirm = true;
        } else if (!strcmp(argv[i], "--trace") && i + 1 < argc) {
            trace = fopen(argv[++i], "wx"); /* never overwrites a capture */
            if (!trace) {
                fprintf(stderr, "%s: %s\n", argv[i], strerror(errno));
                return 2;
            }
        } else {
            usage = true;
        }
    }
    if (usage) {
        printf("usage: tmx-ffb release|stop|measure [--confirm] [--trace NEW_FILE]\n");
        return 2;
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    show_plan(command);
    if (!confirm) {
        printf("DRY RUN: nothing was sent.\n");
        return 0;
    }
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);
    signal(SIGHUP, on_signal);

    struct link l = {.hid = tmx_hid_open(), .steering = -1};
    uint8_t report[64];

    if (!l.hid) {
        printf("cannot open exactly one TMX in joystick mode (044F:B67F)\n");
        return 1;
    }
    on_report(&l, report, tmx_hid_read_now(l.hid, report, sizeof report));

    bool ok;

    if (strcmp(command, "measure")) {
        struct tmx_wheel w;

        tmx_wheel_init(&w, link_write, &l, 1);
        ok = strcmp(command, "stop") ? tmx_wheel_release(&w) : tmx_wheel_stop(&w);
    } else {
        const struct measure_io io = {link_write, &l, link_now, link_steering, link_wait, trace};
        struct measure_result r;

        printf("\nStarting in 5 seconds. HANDS OFF. Press Ctrl-C to stop.\n");
        tmx_hid_listen(l.hid, on_report, &l);
        ok = link_wait(&l, 5000) && measure_run(&io, stdout, &r);
        if (ok)
            printf("RESULT: moves at %.1f%%, a positive level turns %s, forces %s by themselves\n",
                   r.moving_force * 100, r.positive_moves > 0 ? "right" : "left", r.ends_by_itself ? "end" : "may NOT end");
    }
    printf("%s\n", ok ? "Done." : "Did not finish.");
    if (trace)
        fclose(trace);
    tmx_hid_close(l.hid);
    return ok ? 0 : 1;
}
