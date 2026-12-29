/* Runs the whole tmx-switch flow against a fake wheel. No USB code is linked in. */
#include <stdlib.h>

#include "check.h"
#include "tmx_switch.h"

struct fake {
    struct tmx_device dev[4];
    int count;
    bool list_error;
    bool steam, t150;
    int asked;
    enum tmx_send_result send_result;
    uint16_t next_pid[TMX_STEP_COUNT]; /* mode after each step, 0 = never comes back */
    unsigned gone_ms;                  /* time off the bus after a step */
    unsigned steam_starts_at, steam_quits_at, interrupt_at, unplug_at, replug_at;
    bool swap_after_step1;     /* another wheel takes the port during the pause */
    bool returns_on_other_port;

    unsigned now, back_at;
    struct tmx_device returning;
    int sends;
    enum tmx_step sent[8];
    unsigned sent_at[8];
};

static int fake_list(void *ctx, struct tmx_device *out, int cap)
{
    struct fake *f = ctx;

    if (f->list_error)
        return -1;
    if (f->returning.pid && f->now >= f->back_at) {
        f->dev[f->count++] = f->returning;
        f->returning.pid = 0;
    }
    if (f->unplug_at && f->now >= f->unplug_at && f->now < f->replug_at)
        return 0;
    for (int i = 0; i < f->count && i < cap; i++)
        out[i] = f->dev[i];
    return f->count;
}

static enum tmx_send_result fake_send(void *ctx, const struct tmx_device *dev, enum tmx_step step, char *detail,
                                      size_t size)
{
    struct fake *f = ctx;

    CHECK(f->sends < 8);
    f->sent[f->sends] = step;
    f->sent_at[f->sends++] = f->now;
    CHECK(dev->pid == tmx_requests[step].from_pid);
    snprintf(detail, size, "fake result");
    if (f->send_result != TMX_SEND_FAILED) {
        f->returning = *dev;
        f->returning.entry_id++;
        f->returning.owner[0] = '\0';
        f->returning.pid = f->next_pid[step];
        if (f->returns_on_other_port)
            f->returning.location++;
        f->back_at = f->now + f->gone_ms;
        f->count = 0;
    }
    return f->send_result;
}

static bool fake_is_t150(void *ctx, const struct tmx_device *dev)
{
    struct fake *f = ctx;

    CHECK(dev->pid == TMX_PID_INTERMEDIATE); /* nobody else is asked */
    f->asked++;
    return f->t150;
}

static bool fake_steam(void *ctx)
{
    struct fake *f = ctx;

    if (f->steam_quits_at && f->now >= f->steam_quits_at)
        return false;
    return f->steam || (f->steam_starts_at && f->now >= f->steam_starts_at);
}

static void fake_sleep(void *ctx, unsigned ms)
{
    struct fake *f = ctx;

    f->now += ms;
    if (f->swap_after_step1 && f->sends == 1 && f->count == 1 && f->dev[0].pid == TMX_PID_INTERMEDIATE)
        f->dev[0].entry_id = 999;
}

static bool fake_interrupted(void *ctx)
{
    struct fake *f = ctx;

    return f->interrupt_at && f->now >= f->interrupt_at;
}

static struct fake wheel(uint16_t pid)
{
    return (struct fake){
        .dev = {{.entry_id = 100, .location = 0x140000, .pid = pid}},
        .count = 1,
        .send_result = TMX_SEND_LEFT_BUS,
        .next_pid = {TMX_PID_INTERMEDIATE, TMX_PID_NATIVE, T150_PID_NATIVE},
        .gone_ms = 700,
    };
}

static char *output;

static int run(struct fake *f, const char *a, const char *b, const char *c)
{
    char *argv[] = {"tmx-switch", (char *)a, (char *)b, (char *)c, NULL};
    int argc = 1;
    size_t size;
    const struct tmx_io io = {f, fake_list, fake_send, fake_is_t150, fake_steam, fake_sleep, fake_interrupted};

    while (argv[argc])
        argc++;
    free(output);
    FILE *out = open_memstream(&output, &size);
    int rc = tmx_switch_run(argc, argv, &io, out);

    fclose(out);
    return rc;
}

static void test_request_bytes(void)
{
    static const uint8_t expected[3][8] = {{0x41, 0x53, 1, 0, 0, 0, 0, 0}, {0x41, 0x53, 7, 0, 0, 0, 0, 0}, {0x41, 0x53, 6, 0, 0, 0, 0, 0}};

    CHECK(TMX_STEP_COUNT == 3);
    for (int s = 0; s < TMX_STEP_COUNT; s++) {
        struct tmx_setup f = tmx_setup_fields((enum tmx_step)s);

        CHECK(!memcmp(tmx_requests[s].setup, expected[s], 8));
        CHECK(f.type == 0x41 && f.request == 83 && f.value == expected[s][2] && f.index == 0 && f.length == 0);
    }
}

static void test_dry_run_never_sends(void)
{
    static const uint16_t pids[] = {TMX_PID_GIP, TMX_PID_INTERMEDIATE, TMX_PID_NATIVE};
    static const char *const steps[] = {"all", "1", "2"};

    for (int p = 0; p < 3; p++)
        for (int s = 0; s < 3; s++) {
            struct fake f = wheel(pids[p]);

            CHECK(run(&f, "--step", steps[s], NULL) == TMX_EXIT_OK);
            CHECK(f.sends == 0);
        }
    struct fake f = wheel(TMX_PID_GIP);

    CHECK(run(&f, NULL, NULL, NULL) == TMX_EXIT_OK);
    CHECK(f.sends == 0);
    CHECK_CONTAINS(output, "41 53 01 00 00 00 00 00");
    CHECK_CONTAINS(output, "41 53 07 00 00 00 00 00");
    CHECK_CONTAINS(output, "HANDS OFF");
    CHECK_CONTAINS(output, "Quit Steam");
    CHECK_CONTAINS(output, "Ready to switch.");
    CHECK_CONTAINS(output, "DRY RUN: nothing was sent.");

    f.count = 0;
    CHECK(run(&f, NULL, NULL, NULL) == TMX_EXIT_OK);
    CHECK_CONTAINS(output, "Wheel: not found");
    CHECK_CONTAINS(output, "Not ready to switch.");
}

static void test_bad_arguments(void)
{
    struct fake f = wheel(TMX_PID_GIP);

    CHECK(run(&f, "--confrim", NULL, NULL) == TMX_EXIT_USAGE);
    CHECK(run(&f, "--confirm", "--step", NULL) == TMX_EXIT_USAGE);
    CHECK(run(&f, "--confirm", "--step", "3") == TMX_EXIT_USAGE);
    CHECK(run(&f, "--confirm", "--value", "9") == TMX_EXIT_USAGE);
    CHECK(run(&f, "--step", "--confirm", NULL) == TMX_EXIT_USAGE);
    CHECK(run(&f, "--confirm", "--help", NULL) == TMX_EXIT_OK);
    CHECK(f.sends == 0);
}

static void test_full_switch(void)
{
    struct fake f = wheel(TMX_PID_GIP);

    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_OK);
    CHECK(f.sends == 2 && f.sent[0] == TMX_STEP_1 && f.sent[1] == TMX_STEP_2);
    CHECK(f.sent_at[0] >= 5000);                   /* countdown */
    CHECK(f.sent_at[1] >= f.sent_at[0] + 1700);    /* back on the bus, then settled */
    CHECK(f.dev[0].pid == TMX_PID_NATIVE);
    CHECK_CONTAINS(output, "Done.");

    f = wheel(TMX_PID_GIP);
    f.send_result = TMX_SEND_OK;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_OK && f.sends == 2);
}

static void test_single_steps(void)
{
    struct fake f = wheel(TMX_PID_GIP);

    CHECK(run(&f, "--confirm", "--step", "1") == TMX_EXIT_OK);
    CHECK(f.sends == 1 && f.sent[0] == TMX_STEP_1);

    f = wheel(TMX_PID_INTERMEDIATE);
    strcpy(f.dev[0].owner, "some Apple driver");
    CHECK(run(&f, "--confirm", "--step", "2") == TMX_EXIT_OK);
    CHECK(f.sends == 1 && f.sent[0] == TMX_STEP_2);
    CHECK_CONTAINS(output, "CAUTION: other Thrustmaster wheels");
}

static void test_refusals(void)
{
    struct fake f = wheel(TMX_PID_GIP);

    f.count = 0;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_REFUSED && f.sends == 0);

    f = wheel(TMX_PID_GIP);
    f.list_error = true;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_REFUSED && f.sends == 0);

    f = wheel(TMX_PID_GIP);
    f.dev[1] = (struct tmx_device){.entry_id = 200, .location = 0x150000, .pid = TMX_PID_NATIVE};
    f.count = 2;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_REFUSED && f.sends == 0);

    f = wheel(TMX_PID_GIP);
    f.steam = true;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_REFUSED && f.sends == 0);
    CHECK_CONTAINS(output, "Steam is running");

    f = wheel(TMX_PID_GIP);
    strcpy(f.dev[0].owner, "pid 1, other");
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_REFUSED && f.sends == 0);
    CHECK_CONTAINS(output, "held by pid 1, other");

    /* B65D could be another Thrustmaster wheel, so only an explicit --step 2 may touch it. */
    f = wheel(TMX_PID_INTERMEDIATE);
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_REFUSED && f.sends == 0);
    CHECK_CONTAINS(output, "use --step 2");

    f = wheel(TMX_PID_GIP);
    CHECK(run(&f, "--confirm", "--step", "2") == TMX_EXIT_REFUSED && f.sends == 0);

    f = wheel(TMX_PID_NATIVE);
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_OK && f.sends == 0);
}

static void test_failures_stop_at_once(void)
{
    struct fake f = wheel(TMX_PID_GIP);

    f.send_result = TMX_SEND_FAILED;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_FAILED && f.sends == 1);

    f = wheel(TMX_PID_GIP);
    f.next_pid[0] = 0;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_FAILED && f.sends == 1);
    CHECK_CONTAINS(output, "did not come back");
    CHECK_CONTAINS(output, "--step 2");

    f = wheel(TMX_PID_GIP);
    f.next_pid[0] = TMX_PID_GIP;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_FAILED && f.sends == 1);
    CHECK_CONTAINS(output, "Unexpected");

    f = wheel(TMX_PID_GIP);
    f.swap_after_step1 = true;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_FAILED && f.sends == 1);
    CHECK_CONTAINS(output, "not the same wheel");

    f = wheel(TMX_PID_GIP);
    f.steam_starts_at = 6000;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_FAILED && f.sends == 1);
}

static void test_return_port_and_delay(void)
{
    struct fake f = wheel(TMX_PID_GIP);

    f.returns_on_other_port = true;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_FAILED && f.sends == 1);

    f = wheel(TMX_PID_GIP);
    f.gone_ms = 59000; /* the user took a while to click Allow */
    CHECK(run(&f, "--confirm", "--step", "1") == TMX_EXIT_OK && f.sends == 1);
}

static void test_watch(void)
{
    struct fake f = wheel(TMX_PID_GIP);

    CHECK(run(&f, "--watch", NULL, NULL) == TMX_EXIT_OK && f.sends == 0); /* dry run */

    f = wheel(TMX_PID_GIP);
    f.interrupt_at = 60000;
    CHECK(run(&f, "--watch", "--confirm", NULL) == TMX_EXIT_INTERRUPTED);
    CHECK(f.sends == 2 && f.dev[0].pid == TMX_PID_NATIVE); /* once, then leaves it alone */

    f = wheel(TMX_PID_GIP);
    f.next_pid[0] = TMX_PID_GIP; /* comes back unswitched every time */
    f.interrupt_at = 600000;
    run(&f, "--watch", "--confirm", NULL);
    CHECK(f.sends == 1);

    f = wheel(TMX_PID_GIP);
    f.send_result = TMX_SEND_FAILED;
    f.unplug_at = 100000;
    f.replug_at = 110000;
    f.interrupt_at = 600000;
    run(&f, "--watch", "--confirm", NULL);
    CHECK(f.sends == 2 && f.sent_at[1] > 110000); /* tries again only after a replug */

    f = wheel(TMX_PID_GIP);
    f.steam = true;
    f.steam_quits_at = 50000;
    f.interrupt_at = 100000;
    run(&f, "--watch", "--confirm", NULL);
    CHECK(f.sends == 2 && f.sent_at[0] >= 55000);
    CHECK_CONTAINS(output, "Waiting.");

    f = wheel(TMX_PID_INTERMEDIATE); /* could be another Thrustmaster wheel */
    f.interrupt_at = 60000;
    run(&f, "--watch", "--confirm", NULL);
    CHECK(f.sends == 0);
}

static void test_t150(void)
{
    struct fake f = wheel(TMX_PID_INTERMEDIATE);

    f.t150 = true;
    CHECK(run(&f, NULL, NULL, NULL) == TMX_EXIT_OK && f.sends == 0); /* dry run */
    CHECK_CONTAINS(output, "41 53 06 00 00 00 00 00");
    CHECK_CONTAINS(output, "Ready to switch.");
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_OK);
    CHECK(f.sends == 1 && f.sent[0] == T150_STEP && f.dev[0].pid == T150_PID_NATIVE);
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_OK && f.sends == 1); /* done already */

    f = wheel(TMX_PID_INTERMEDIATE); /* the TMX's value must never get to a T150 */
    f.t150 = true;
    CHECK(run(&f, "--confirm", "--step", "2") == TMX_EXIT_REFUSED && f.sends == 0);

    f = wheel(TMX_PID_INTERMEDIATE);
    f.t150 = f.steam = true;
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_REFUSED && f.sends == 0);

    f = wheel(TMX_PID_INTERMEDIATE);
    f.t150 = true;
    f.interrupt_at = 60000;
    run(&f, "--watch", "--confirm", NULL);
    CHECK(f.sends == 1 && f.sent[0] == T150_STEP && f.sent_at[0] >= 9000);

    f = wheel(TMX_PID_INTERMEDIATE); /* some other wheel is asked once and left alone */
    f.interrupt_at = 60000;
    run(&f, "--watch", "--confirm", NULL);
    CHECK(f.sends == 0 && f.asked == 1);

    f = wheel(TMX_PID_GIP); /* a TMX is not asked while it passes through B65D, except before step 2 */
    f.interrupt_at = 60000;
    run(&f, "--watch", "--confirm", NULL);
    CHECK(f.sends == 2 && f.asked == 1);
}

static void test_interrupts(void)
{
    struct fake f = wheel(TMX_PID_GIP);

    f.interrupt_at = 3000; /* countdown */
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_INTERRUPTED && f.sends == 0);
    CHECK_CONTAINS(output, "Nothing was sent");

    f = wheel(TMX_PID_GIP);
    f.interrupt_at = 5300; /* while the wheel is off the bus */
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_INTERRUPTED && f.sends == 1);

    f = wheel(TMX_PID_GIP);
    f.interrupt_at = 6000; /* pause before step 2 */
    CHECK(run(&f, "--confirm", NULL, NULL) == TMX_EXIT_INTERRUPTED && f.sends == 1);
    CHECK_CONTAINS(output, "Interrupted before step 2");
}

int main(void)
{
    test_request_bytes();
    test_dry_run_never_sends();
    test_bad_arguments();
    test_full_switch();
    test_single_steps();
    test_refusals();
    test_failures_stop_at_once();
    test_return_port_and_delay();
    test_t150();
    test_interrupts();
    test_watch();
    free(output);
    return check_report("switch");
}
