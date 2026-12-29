#include "wheel_lock.h"

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

enum { SERVICE_LETS_GO_MS = 900 }; /* it looks every 500 ms */

static int fd = -1;

static bool home_path(char *buf, size_t size, const char *rest)
{
    const char *home = getenv("HOME");

    return home && (size_t)snprintf(buf, size, "%s/Library/Application Support/%s", home, rest) < size;
}

/* The service holds a lock of its own for as long as it runs. */
static bool service_runs(void)
{
    char path[PATH_MAX];
    struct flock l = {.l_type = F_WRLCK, .l_whence = SEEK_SET};

    if (!home_path(path, sizeof path, "t150ffb/endpoint.lock"))
        return false;
    const int f = open(path, O_WRONLY | O_CLOEXEC);

    if (f < 0)
        return false;
    const bool runs = fcntl(f, F_GETLK, &l) == 0 && l.l_type != F_UNLCK;

    close(f);
    return runs;
}

bool wheel_lock_take(void)
{
    char path[PATH_MAX];

    if (fd >= 0)
        return true;
    if (!home_path(path, sizeof path, "tmxffb"))
        return false;
    mkdir(path, 0755);
    home_path(path, sizeof path, "tmxffb/wheel.lock");
    const int f = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0644);

    if (f < 0)
        return false;
    for (int tries = 0; flock(f, LOCK_EX | LOCK_NB) != 0; tries++) { /* the service asks by locking for a moment */
        if (tries == 5 || (errno != EWOULDBLOCK && errno != EINTR)) {
            close(f);
            return false;
        }
        usleep(2000);
    }
    fd = f;
    if (service_runs())
        usleep(SERVICE_LETS_GO_MS * 1000);
    return true;
}

void wheel_lock_release(void)
{
    if (fd >= 0)
        close(fd);
    fd = -1;
}
