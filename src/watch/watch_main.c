/*
 * tmx-watch - show and record what the TMX sends in HID joystick mode (B67F).
 *
 * Read-only: opens the wheel shared, listens for input reports, and never
 * sends a report of any kind. ETS2 and other programs can keep using the wheel.
 */
#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "tmx_hid.h"
#include "tmx_report.h"

static struct {
    FILE *record;
    double start;
    unsigned long total, changed;
    uint8_t last[64];
    size_t last_len;
    bool quiet;
} w;

static volatile sig_atomic_t stop_requested;

static void on_signal(int sig)
{
    (void)sig;
    stop_requested = 1;
}

static double now(void) { return (double)clock_gettime_nsec_np(CLOCK_UPTIME_RAW) * 1e-9; }

static void on_report(void *ctx, const uint8_t *r, size_t len)
{
    struct tmx_input in;
    const double t = now() - w.start;

    (void)ctx;
    if (len > sizeof w.last)
        return;
    w.total++;
    if (len == w.last_len && !memcmp(r, w.last, len))
        return;
    memcpy(w.last, r, len);
    w.last_len = len;
    w.changed++;
    if (w.record) {
        fprintf(w.record, "%.4f ", t);
        for (size_t i = 0; i < len; i++)
            fprintf(w.record, " %02x", r[i]);
        fprintf(w.record, "\n");
    }
    if (w.quiet)
        return;
    enum tmx_report_status s = tmx_report_decode(r, len, &in);

    if (s == TMX_REPORT_OK)
        printf("%8.3f steering=%5u brake=%4u gas=%4u clutch=%4u hat=%2d buttons=0x%04x\n", t, in.steering, in.brake,
               in.gas, in.clutch, in.hat, in.buttons);
    else
        printf("%8.3f %s (id 0x%02x, %zu bytes)\n", t, tmx_report_status_text(s), r[0], len);
}

int main(int argc, char **argv)
{
    double seconds = 0;

    for (int i = 1; i < argc; i++) {
        if (i + 1 < argc && !strcmp(argv[i], "--seconds")) {
            seconds = atof(argv[++i]);
        } else if (i + 1 < argc && !strcmp(argv[i], "--record")) {
            w.record = fopen(argv[++i], "wx"); /* never overwrites a capture */
            if (!w.record) {
                fprintf(stderr, "%s: %s\n", argv[i], strerror(errno));
                return 2;
            }
        } else if (!strcmp(argv[i], "--quiet")) {
            w.quiet = true;
        } else {
            fprintf(stderr, "usage: tmx-watch [--seconds N] [--record NEW_FILE] [--quiet]\n");
            return 2;
        }
    }
    setvbuf(stdout, NULL, _IOLBF, 0);
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);

    struct tmx_hid *h = tmx_hid_open();

    if (!h) {
        fprintf(stderr, "cannot open exactly one TMX in joystick mode (044F:B67F). Run tmx-switch first.\n");
        return 1;
    }
    if (w.record)
        fprintf(w.record, "# TMX 044F:B67F input reports, changes only: seconds, then bytes as hex\n");
    w.start = now();
    tmx_hid_listen(h, on_report, NULL);
    while (!stop_requested && !tmx_hid_gone(h) && (seconds <= 0 || now() - w.start < seconds))
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);

    const bool gone = tmx_hid_gone(h);

    tmx_hid_close(h);
    printf("%lu reports in %.1f s, %lu different from the one before%s\n", w.total, now() - w.start, w.changed,
           gone ? ", wheel disconnected" : "");
    if (w.record && fclose(w.record)) {
        perror("recording");
        return 1;
    }
    return gone;
}
