#include "tmx_switch.h"

#include <string.h>

enum {
    COUNTDOWN_S = 5,
    POLL_MS = 100,
    SETTLE_MS = 1000,
    /* Long, because macOS may first ask whether to allow the "new" accessory. */
    REENUMERATE_TIMEOUT_MS = 60000,
    WATCH_MS = 1000,
    UNPLUGGED_MS = 4000, /* longer than the wheel is ever gone during a switch */
};

const struct tmx_request tmx_requests[TMX_STEP_COUNT] = {
    [TMX_STEP_1] = {TMX_PID_GIP, TMX_PID_INTERMEDIATE, {0x41, 0x53, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00}},
    [TMX_STEP_2] = {TMX_PID_INTERMEDIATE, TMX_PID_NATIVE, {0x41, 0x53, 0x07, 0x00, 0x00, 0x00, 0x00, 0x00}},
    [T150_STEP] = {TMX_PID_INTERMEDIATE, T150_PID_NATIVE, {0x41, 0x53, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00}},
};

struct tmx_setup tmx_setup_fields(enum tmx_step step)
{
    const uint8_t *b = tmx_requests[step].setup;

    return (struct tmx_setup){
        .type = b[0],
        .request = b[1],
        .value = (uint16_t)(b[2] | b[3] << 8),
        .index = (uint16_t)(b[4] | b[5] << 8),
        .length = (uint16_t)(b[6] | b[7] << 8),
    };
}

static void usage(FILE *out)
{
    fprintf(out, "usage: tmx-switch [--step all|1|2 | --watch] [--confirm]\n"
                 "\n"
                 "Switches a Thrustmaster TMX from its power-on mode (B67E) to HID joystick mode (B67F),\n"
                 "or a T150 from B65D to B677. A wheel in B65D is asked first whether it is a T150.\n"
                 "Without --confirm it only shows what it would do and sends nothing.\n"
                 "\n"
                 "  --step all   both steps, B67E -> B65D -> B67F (default)\n"
                 "  --step 1     only B67E -> B65D\n"
                 "  --step 2     only B65D -> B67F, to finish a switch that stopped half way\n"
                 "  --watch      keep running and switch the wheel each time it is plugged in\n"
                 "  --confirm    really send the requests to the wheel\n");
}

static void print_plan(FILE *out, enum tmx_step first, enum tmx_step last)
{
    fprintf(out, "Requests:\n");
    for (int s = first; s <= (int)last; s++) {
        const struct tmx_request *r = &tmx_requests[s];

        fprintf(out, "  step %d, to %04X:%04X, expecting %04X:", s == T150_STEP ? 1 : s + 1, TMX_VENDOR, r->from_pid, r->to_pid);
        for (size_t i = 0; i < sizeof r->setup; i++)
            fprintf(out, " %02x", r->setup[i]);
        fprintf(out, "\n");
    }
    fprintf(out, "\nBefore you use --confirm:\n"
                 "  - HANDS OFF the wheel: the rim may spin by itself to calibrate.\n"
                 "  - Put it on a stable surface, away from hair, cables and cups.\n"
                 "  - Connect its power adapter.\n"
                 "  - Quit Steam completely.\n"
                 "  - macOS may ask to allow a new accessory, once per step. Click Allow.\n"
                 "  - Afterwards the wheel may feel stiff. Unplugging it should undo the switch.\n\n");
}

static void print_devices(FILE *out, const struct tmx_device *d, int n)
{
    if (n == 0)
        fprintf(out, "Wheel: not found\n");
    for (int i = 0; i < n; i++)
        fprintf(out, "Wheel: %04X:%04X at USB location 0x%08x%s%s\n", TMX_VENDOR, d[i].pid, d[i].location,
                d[i].owner[0] ? ", held by " : "", d[i].owner);
}

static int list_devices(const struct tmx_io *io, struct tmx_device *d, int cap, FILE *out)
{
    int n = io->list(io->ctx, d, cap);

    if (n < 0)
        fprintf(out, "Could not read the list of USB devices.\n");
    return n;
}

/* Explains why this step must not be sent now, or returns true. */
static bool preflight(const struct tmx_io *io, FILE *out, enum tmx_step step, const struct tmx_device *d, int n)
{
    const uint16_t want = tmx_requests[step].from_pid;

    if (n != 1) {
        fprintf(out, "Refusing: need exactly one wheel connected, found %d.\n", n);
        return false;
    }
    if (d->pid != want) {
        fprintf(out, "Refusing: step %d needs the wheel in mode %04X, it is in %04X.\n", step == T150_STEP ? 1 : step + 1, want, d->pid);
        if (step == TMX_STEP_1 && d->pid == TMX_PID_INTERMEDIATE)
            fprintf(out, "If this is a TMX that stopped half way, use --step 2.\n");
        return false;
    }
    if (want == TMX_PID_INTERMEDIATE && io->is_t150(io->ctx, d) != (step == T150_STEP)) {
        fprintf(out, step == T150_STEP ? "Refusing: the wheel does not say that it is a T150.\n"
                                       : "Refusing: this is a T150, not a TMX. Leave out --step.\n");
        return false;
    }
    if (io->steam_running(io->ctx)) {
        fprintf(out, "Refusing: Steam is running. Quit it completely and try again.\n");
        return false;
    }
    /* In B65D macOS drives the wheel itself, so an owner is only a problem in B67E. */
    if (step == TMX_STEP_1 && d->owner[0]) {
        fprintf(out, "Refusing: the wheel is held by %s. Quit that program and try again.\n", d->owner);
        return false;
    }
    return true;
}

static bool wait_ms(const struct tmx_io *io, unsigned ms)
{
    for (unsigned t = 0; t < ms; t += POLL_MS) {
        if (io->interrupted(io->ctx))
            return false;
        io->sleep_ms(io->ctx, POLL_MS);
    }
    return !io->interrupted(io->ctx);
}

/* Waits until the wheel is back on the same port as a new device. */
static int wait_for_mode(const struct tmx_io *io, FILE *out, enum tmx_step step, struct tmx_device *dev)
{
    const uint16_t want = tmx_requests[step].to_pid;

    fprintf(out, "Waiting for the wheel to come back as %04X...\n", want);
    for (unsigned t = 0; t < REENUMERATE_TIMEOUT_MS; t += POLL_MS) {
        struct tmx_device d[8];
        int n = list_devices(io, d, 8, out);

        if (n < 0)
            return TMX_EXIT_FAILED;
        for (int i = 0; i < n; i++) {
            if (d[i].location != dev->location || d[i].entry_id == dev->entry_id)
                continue;
            if (d[i].pid != want) {
                fprintf(out, "Unexpected: the wheel came back as %04X. Stopping. Unplug it to start over.\n", d[i].pid);
                return TMX_EXIT_FAILED;
            }
            *dev = d[i];
            fprintf(out, "The wheel is now in mode %04X.\n", want);
            return TMX_EXIT_OK;
        }
        if (!wait_ms(io, POLL_MS)) {
            fprintf(out, "Interrupted after step %d was sent. No further request will be sent.\n", step + 1);
            return TMX_EXIT_INTERRUPTED;
        }
    }
    fprintf(out, "The wheel did not come back as %04X. Nothing is retried.\n", want);
    if (step == TMX_STEP_1)
        fprintf(out, "If macOS asked about a new accessory, click Allow, then run --step 2.\n");
    fprintf(out, "Otherwise unplug the wheel to start over.\n");
    return TMX_EXIT_FAILED;
}

static int send_steps(const struct tmx_io *io, FILE *out, enum tmx_step first, enum tmx_step last)
{
    struct tmx_device dev = {0};

    for (int s = first; s <= (int)last; s++) {
        const int nothing_sent = s == (int)first ? TMX_EXIT_REFUSED : TMX_EXIT_FAILED;
        struct tmx_device d[8];
        char detail[128] = "";
        int n = list_devices(io, d, 8, out);

        if (n < 0 || !preflight(io, out, (enum tmx_step)s, d, n))
            return nothing_sent;
        if (s != (int)first && d[0].entry_id != dev.entry_id) {
            fprintf(out, "Refusing: this is not the same wheel as in step %d.\n", s);
            return nothing_sent;
        }
        dev = d[0];

        fprintf(out, "Sending step %d...\n", s - (int)first + 1);
        fflush(out);
        enum tmx_send_result r = io->send(io->ctx, &dev, (enum tmx_step)s, detail, sizeof detail);

        fprintf(out, "Result: %s%s\n", detail,
                r == TMX_SEND_LEFT_BUS ? " (normal: the wheel disconnects before it can answer)" : "");
        if (r == TMX_SEND_FAILED) {
            fprintf(out, "The request was not accepted. Stopping.\n");
            return TMX_EXIT_FAILED;
        }
        int rc = wait_for_mode(io, out, (enum tmx_step)s, &dev);

        if (rc != TMX_EXIT_OK)
            return rc;
        if (s < (int)last && !wait_ms(io, SETTLE_MS)) {
            fprintf(out, "Interrupted before step %d. It was not sent.\n", s + 2);
            return TMX_EXIT_INTERRUPTED;
        }
    }
    fprintf(out, "Done.%s\n", last != TMX_STEP_1 ? " Keep your hands off until the wheel stops moving." : "");
    return TMX_EXIT_OK;
}

static bool countdown(const struct tmx_io *io, FILE *out)
{
    fprintf(out, "Sending in %d seconds. HANDS OFF THE WHEEL. Press Ctrl-C to cancel.\n", COUNTDOWN_S);
    fflush(out);
    return wait_ms(io, COUNTDOWN_S * 1000);
}

/*
 * Switches every wheel that shows up in power-on mode, once per plug-in. After
 * a failure it does nothing more until the wheel has been unplugged. While
 * Steam or another program is in the way, it waits.
 */
static int watch(const struct tmx_io *io, FILE *out)
{
    bool failed = false, blocked = false;
    unsigned absent_ms = 0, waiting_ms = 0;

    fprintf(out, "Watching for the wheel.\n");
    while (wait_ms(io, WATCH_MS)) {
        struct tmx_device d[8];
        const int n = list_devices(io, d, 8, out);

        absent_ms = n == 0 ? absent_ms + WATCH_MS : 0;
        if (absent_ms >= UNPLUGGED_MS)
            failed = blocked = false;
        /* A TMX passes through B65D too when somebody else switches it, so only a wheel that stays there is asked. */
        waiting_ms = n == 1 && d[0].pid == TMX_PID_INTERMEDIATE ? waiting_ms + WATCH_MS : 0;
        if (failed || n != 1 || (d[0].pid != TMX_PID_GIP && waiting_ms < UNPLUGGED_MS))
            continue;
        const bool t150 = d[0].pid == TMX_PID_INTERMEDIATE;

        if (t150 && !io->is_t150(io->ctx, &d[0])) {
            fprintf(out, "There is a Thrustmaster wheel in B65D that is no T150. Leaving it alone.\n");
            failed = true;
            continue;
        }
        if (io->steam_running(io->ctx) || (!t150 && d[0].owner[0])) {
            if (!blocked)
                fprintf(out, "The wheel needs switching, but Steam or another program is using it. Waiting.\n");
            blocked = true;
            continue;
        }
        blocked = false;
        if (!countdown(io, out))
            break;
        failed = send_steps(io, out, t150 ? T150_STEP : TMX_STEP_1, t150 ? T150_STEP : TMX_STEP_2) != TMX_EXIT_OK;
    }
    fprintf(out, "Stopped watching.\n");
    return TMX_EXIT_INTERRUPTED;
}

int tmx_switch_run(int argc, char *const *argv, const struct tmx_io *io, FILE *out)
{
    enum tmx_step first = TMX_STEP_1, last = TMX_STEP_2;
    bool confirm = false, keep_watching = false, chosen = false;
    struct tmx_device d[8];

    for (int i = 1; i < argc; i++) {
        const char *step = !strcmp(argv[i], "--step") && i + 1 < argc ? argv[++i] : NULL;

        chosen = chosen || step;
        if (step && !strcmp(step, "all")) {
            first = TMX_STEP_1;
            last = TMX_STEP_2;
        } else if (step && !strcmp(step, "1")) {
            first = last = TMX_STEP_1;
        } else if (step && !strcmp(step, "2")) {
            first = last = TMX_STEP_2;
        } else if (!step && !strcmp(argv[i], "--confirm")) {
            confirm = true;
        } else if (!step && !strcmp(argv[i], "--watch")) {
            keep_watching = true;
        } else {
            usage(out);
            return !step && !strcmp(argv[i], "--help") ? TMX_EXIT_OK : TMX_EXIT_USAGE;
        }
    }

    if (confirm && keep_watching) {
        print_plan(out, first, last);
        print_plan(out, T150_STEP, T150_STEP);
        return watch(io, out);
    }
    int n = list_devices(io, d, 8, out);

    if (n < 0)
        return TMX_EXIT_REFUSED;
    if (!chosen && n == 1 && d[0].pid == TMX_PID_INTERMEDIATE && io->is_t150(io->ctx, &d[0]))
        first = last = T150_STEP;
    print_plan(out, first, last);
    print_devices(out, d, n);
    if (n == 1 && (d[0].pid == TMX_PID_NATIVE || d[0].pid == T150_PID_NATIVE)) {
        fprintf(out, "It is already in HID joystick mode. Nothing to do.\n");
        return TMX_EXIT_OK;
    }
    if (first == TMX_STEP_2)
        fprintf(out, "CAUTION: other Thrustmaster wheels also use B65D. Only continue if this is a TMX.\n");

    const bool ready = preflight(io, out, first, d, n);

    if (!confirm) {
        fprintf(out, "%s\nDRY RUN: nothing was sent.\n", ready ? "Ready to switch." : "Not ready to switch.");
        return TMX_EXIT_OK;
    }
    if (!ready)
        return TMX_EXIT_REFUSED;

    if (!countdown(io, out)) {
        fprintf(out, "Cancelled. Nothing was sent.\n");
        return TMX_EXIT_INTERRUPTED;
    }
    return send_steps(io, out, first, last);
}
