/* The wheel lock, from both sides: ours, and the background service's, with IOKit replaced. */
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/hid/IOHIDManager.h>
#include <sys/stat.h>
#include <sys/wait.h>

static int writes, opens;
static unsigned char last[16];

static IOReturn fake_set_report(IOHIDDeviceRef d, IOHIDReportType t, CFIndex id, const uint8_t *p, CFIndex len)
{
    (void)d, (void)t, (void)id;
    writes++;
    memcpy(last, p, (size_t)len);
    return kIOReturnSuccess;
}
static IOReturn fake_close(IOHIDDeviceRef d, IOOptionBits o)
{
    (void)d, (void)o;
    opens--;
    return kIOReturnSuccess;
}
#define IOHIDDeviceSetReport fake_set_report
#define IOHIDDeviceClose fake_close
#include "../third_party/crossover-wheel/src/t150d/hid_darwin.c"

#include "check.h"
#include "wheel_lock.h"

static void hold_like_another_program(int ready[2], int done[2])
{
    char c;

    if (!wheel_lock_take())
        _exit(1);
    if (write(ready[1], "x", 1) != 1 || read(done[0], &c, 1) < 0)
        _exit(1);
    _exit(0); /* without releasing it, like a crash */
}

int main(void)
{
    char home[] = "/tmp/tmx_lock_XXXXXX", path[256];
    int ready[2], done[2], status, dummy;
    char c;

    CHECK(mkdtemp(home) != NULL);
    setenv("HOME", home, 1);
    CHECK(!wheel_lock_take()); /* no such folder yet: no lock, no forces */
    snprintf(path, sizeof path, "%s/Library", home);
    mkdir(path, 0755);
    snprintf(path, sizeof path, "%s/Library/Application Support", home);
    mkdir(path, 0755);

    CHECK(!wheel_is_claimed());
    CHECK(wheel_lock_take() && wheel_lock_take() && wheel_is_claimed());
    wheel_lock_release();
    CHECK(!wheel_is_claimed());

    /* the service has the wheel, then another program claims it */
    struct hid_be h = {.wheel = &t150_wheel_tmx, .dev = (IOHIDDeviceRef)&dummy, .opened = 1};

    opens = 1;
    yield_if_claimed(&h);
    CHECK(h.dev != NULL && writes == 0);
    CHECK(pipe(ready) == 0 && pipe(done) == 0);
    const pid_t child = fork();

    if (!child)
        hold_like_another_program(ready, done);
    CHECK(read(ready[0], &c, 1) == 1);
    CHECK(!wheel_lock_take()); /* one at a time */
    yield_if_claimed(&h);
    CHECK(h.dev == NULL && opens == 0 && writes > 1);
    CHECK(last[0] == 0x42 && last[1] == 0x00); /* the session is closed last */
    writes = 0;
    CHECK(acquire(&h) == -1 && writes == 0); /* and it does not come back for it */
    CHECK(write(done[1], "x", 1) == 1);
    waitpid(child, &status, 0);
    CHECK(status == 0);
    CHECK(!wheel_is_claimed() && wheel_lock_take());
    wheel_lock_release();

    /* a TMX is never sent the T150's mode switch */
    CHECK(t150_wheel_tmx.boot_pid == 0 && t150_wheel_tmx.range_max == 900);
    snprintf(path, sizeof path, "rm -rf '%s'", home);
    system(path);
    return check_report("lock");
}
