/*
 * tmx-switch - macOS backend for tmx_switch.c.
 *
 * Uses Apple's IOUSBLib. The device is never opened, seized or claimed: Apple
 * documents that DeviceRequestTO works without that. There is one place that
 * writes to USB, usb_send(), and it can only send an entry of tmx_requests.
 */
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <libproc.h>
#include <mach/mach_error.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "tmx_switch.h"

static volatile sig_atomic_t stop_requested;

static void on_signal(int sig)
{
    (void)sig;
    stop_requested = 1;
}

static bool registry_number(io_service_t s, CFStringRef key, uint32_t *out)
{
    CFTypeRef v = IORegistryEntryCreateCFProperty(s, key, kCFAllocatorDefault, 0);
    bool ok = v && CFGetTypeID(v) == CFNumberGetTypeID() && CFNumberGetValue(v, kCFNumberSInt32Type, out);

    if (v)
        CFRelease(v);
    return ok;
}

static bool read_device(io_service_t s, struct tmx_device *d)
{
    uint32_t vendor, pid;

    memset(d, 0, sizeof *d);
    if (!registry_number(s, CFSTR("idVendor"), &vendor) || !registry_number(s, CFSTR("idProduct"), &pid) ||
        vendor != TMX_VENDOR || (pid != TMX_PID_GIP && pid != TMX_PID_INTERMEDIATE && pid != TMX_PID_NATIVE &&
         pid != T150_PID_NATIVE) ||
        !registry_number(s, CFSTR("locationID"), &d->location) ||
        IORegistryEntryGetRegistryEntryID(s, &d->entry_id) != KERN_SUCCESS)
        return false;
    d->pid = (uint16_t)pid;

    CFTypeRef owner = IORegistryEntryCreateCFProperty(s, CFSTR("UsbExclusiveOwner"), kCFAllocatorDefault, 0);

    if (owner) {
        if (CFGetTypeID(owner) != CFStringGetTypeID() ||
            !CFStringGetCString(owner, d->owner, sizeof d->owner, kCFStringEncodingUTF8))
            strlcpy(d->owner, "another program", sizeof d->owner);
        CFRelease(owner);
    }
    return true;
}

static int usb_list(void *ctx, struct tmx_device *out, int cap)
{
    io_iterator_t it;
    io_service_t s;
    int n = 0;

    (void)ctx;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it) != KERN_SUCCESS)
        return -1;
    while ((s = IOIteratorNext(it))) {
        if (n < cap && read_device(s, &out[n]))
            n++;
        IOObjectRelease(s);
    }
    IOObjectRelease(it);
    return n;
}

static IOUSBDeviceInterface182 **device_interface(io_service_t s)
{
    IOCFPlugInInterface **plugin = NULL;
    IOUSBDeviceInterface182 **dev = NULL;
    SInt32 score;

    if (IOCreatePlugInInterfaceForService(s, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &plugin, &score) !=
            kIOReturnSuccess ||
        !plugin)
        return NULL;
    (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID182), (LPVOID *)&dev);
    IODestroyPlugInInterface(plugin);
    return dev;
}

static enum tmx_send_result classify(IOReturn r)
{
    switch (r) {
    case kIOReturnSuccess:
        return TMX_SEND_OK;
    case kIOReturnNotResponding:
    case kIOReturnNoDevice:
    case kIOReturnAborted:
    case kIOUSBPipeStalled:
    case kIOUSBTransactionTimeout:
        return TMX_SEND_LEFT_BUS;
    default:
        return TMX_SEND_FAILED;
    }
}

static enum tmx_send_result usb_send(void *ctx, const struct tmx_device *want, enum tmx_step step, char *detail,
                                     size_t detail_size)
{
    const struct tmx_setup f = tmx_setup_fields(step);
    IOUSBDevRequestTO req = {
        .bmRequestType = f.type,
        .bRequest = f.request,
        .wValue = f.value,
        .wIndex = f.index,
        .wLength = f.length,
        .pData = NULL,
        .noDataTimeout = 1000,
        .completionTimeout = 1000,
    };
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(want->entry_id));
    struct tmx_device now;
    enum tmx_send_result result = TMX_SEND_FAILED;

    (void)ctx;
    if (!s || !read_device(s, &now) || now.pid != tmx_requests[step].from_pid) {
        snprintf(detail, detail_size, "the wheel is gone or changed mode, nothing was sent");
    } else {
        IOUSBDeviceInterface182 **dev = device_interface(s);

        if (!dev) {
            snprintf(detail, detail_size, "no USB interface for the wheel, nothing was sent");
        } else {
            IOReturn r = (*dev)->DeviceRequestTO(dev, &req);

            snprintf(detail, detail_size, "0x%08x %s", r, mach_error_string(r));
            result = classify(r);
            (*dev)->Release(dev);
        }
    }
    if (s)
        IOObjectRelease(s);
    return result;
}

/*
 * The model query of Linux's hid-thrustmaster: a T150 answers with attachment 6 and model 3. crossover-wheel measured
 * it on a real one from an ordinary user's program on macOS. It only reads.
 */
static bool is_t150(void *ctx, const struct tmx_device *want)
{
    uint8_t answer[16] = {0};
    IOUSBDevRequestTO req = {
        .bmRequestType = 0xc1,
        .bRequest = 73,
        .wLength = sizeof answer,
        .pData = answer,
        .noDataTimeout = 1000,
        .completionTimeout = 1000,
    };
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(want->entry_id));
    IOUSBDeviceInterface182 **dev = s ? device_interface(s) : NULL;
    bool ok = false;

    (void)ctx;
    if (dev) {
        ok = (*dev)->DeviceRequestTO(dev, &req) == kIOReturnSuccess && req.wLenDone >= 8 && answer[6] == 6 && answer[7] == 3;
        (*dev)->Release(dev);
    }
    if (s)
        IOObjectRelease(s);
    return ok;
}

/* Counts as running if we cannot tell. */
static bool steam_running(void *ctx)
{
    static pid_t pids[16384];
    int n = proc_listallpids(pids, sizeof pids);

    (void)ctx;
    for (int i = 0; i < n; i++) {
        char name[64] = "";

        if (proc_name(pids[i], name, sizeof name) > 0 && !strcmp(name, "steam_osx"))
            return true;
    }
    return n <= 0;
}

static void sleep_ms(void *ctx, unsigned ms)
{
    (void)ctx;
    usleep(ms * 1000);
}

static bool interrupted(void *ctx)
{
    (void)ctx;
    return stop_requested;
}

int main(int argc, char **argv)
{
    const struct tmx_io io = {NULL, usb_list, usb_send, is_t150, steam_running, sleep_ms, interrupted};

    setvbuf(stdout, NULL, _IOLBF, 0);
    signal(SIGINT, on_signal);
    signal(SIGTERM, on_signal);
    signal(SIGHUP, on_signal);
    return tmx_switch_run(argc, argv, &io, stdout);
}
