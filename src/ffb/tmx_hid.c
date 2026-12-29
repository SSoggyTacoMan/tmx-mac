#include "tmx_hid.h"

#include <IOKit/hid/IOHIDLib.h>
#include <stdlib.h>

enum { VENDOR = 0x044f, PID_TMX = 0xb67f, PID_T150 = 0xb677 };

struct tmx_hid {
    IOHIDDeviceRef dev;
    tmx_hid_report cb;
    void *ctx;
    uint8_t buffer[64];
    bool gone;
};

static CFDictionaryRef matching(int pid)
{
    const int vendor = VENDOR;
    CFNumberRef v = CFNumberCreate(NULL, kCFNumberIntType, &vendor), p = CFNumberCreate(NULL, kCFNumberIntType, &pid);
    const void *keys[] = {CFSTR(kIOHIDVendorIDKey), CFSTR(kIOHIDProductIDKey)}, *values[] = {v, p};
    CFDictionaryRef d = CFDictionaryCreate(NULL, keys, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

    CFRelease(v);
    CFRelease(p);
    return d;
}

static IOHIDDeviceRef find_wheel(void)
{
    IOHIDManagerRef m = IOHIDManagerCreate(NULL, kIOHIDOptionsTypeNone);
    CFDictionaryRef wheels[] = {matching(PID_TMX), matching(PID_T150)};
    CFArrayRef either = CFArrayCreate(NULL, (const void **)wheels, 2, &kCFTypeArrayCallBacks);
    IOHIDDeviceRef dev = NULL;

    IOHIDManagerSetDeviceMatchingMultiple(m, either);
    CFSetRef set = IOHIDManagerCopyDevices(m);

    if (set && CFSetGetCount(set) == 1) {
        CFSetGetValues(set, (const void **)&dev);
        CFRetain(dev);
    }
    if (set)
        CFRelease(set);
    CFRelease(either);
    CFRelease(wheels[0]);
    CFRelease(wheels[1]);
    CFRelease(m);
    return dev;
}

struct tmx_hid *tmx_hid_open(void)
{
    IOHIDDeviceRef dev = find_wheel();
    struct tmx_hid *h = NULL;

    if (dev && IOHIDDeviceOpen(dev, kIOHIDOptionsTypeNone) == kIOReturnSuccess)
        h = calloc(1, sizeof *h);
    if (h)
        h->dev = dev;
    else if (dev)
        CFRelease(dev);
    return h;
}

void tmx_hid_close(struct tmx_hid *h)
{
    if (!h)
        return;
    tmx_hid_listen(h, NULL, NULL);
    IOHIDDeviceClose(h->dev, kIOHIDOptionsTypeNone);
    CFRelease(h->dev);
    free(h);
}

bool tmx_hid_write(void *ctx, const uint8_t *packet, size_t len)
{
    struct tmx_hid *h = ctx;

    /* Report ID 0: the wheel takes the raw packet, not its declared report 0x0A. */
    return IOHIDDeviceSetReport(h->dev, kIOHIDReportTypeOutput, 0, packet, (CFIndex)len) == kIOReturnSuccess;
}

size_t tmx_hid_read_now(struct tmx_hid *h, uint8_t *buf, size_t cap)
{
    CFIndex len = (CFIndex)cap;

    return IOHIDDeviceGetReport(h->dev, kIOHIDReportTypeInput, 0x07, buf, &len) == kIOReturnSuccess ? (size_t)len : 0;
}

static void on_report(void *ctx, IOReturn result, void *sender, IOHIDReportType type, uint32_t id, uint8_t *r,
                      CFIndex len)
{
    struct tmx_hid *h = ctx;

    (void)sender, (void)type, (void)id;
    if (result == kIOReturnSuccess && len > 0 && h->cb)
        h->cb(h->ctx, r, (size_t)len);
}

static void on_removed(void *ctx, IOReturn result, void *sender)
{
    (void)result, (void)sender;
    ((struct tmx_hid *)ctx)->gone = true;
}

void tmx_hid_listen(struct tmx_hid *h, tmx_hid_report cb, void *ctx)
{
    const bool was = h->cb != NULL;

    h->cb = cb;
    h->ctx = ctx;
    if (cb && !was) {
        IOHIDDeviceRegisterInputReportCallback(h->dev, h->buffer, sizeof h->buffer, on_report, h);
        IOHIDDeviceRegisterRemovalCallback(h->dev, on_removed, h);
        IOHIDDeviceScheduleWithRunLoop(h->dev, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    } else if (!cb && was) {
        IOHIDDeviceUnscheduleFromRunLoop(h->dev, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
        IOHIDDeviceRegisterInputReportCallback(h->dev, h->buffer, sizeof h->buffer, NULL, NULL);
        IOHIDDeviceRegisterRemovalCallback(h->dev, NULL, NULL);
    }
}

bool tmx_hid_gone(const struct tmx_hid *h) { return h->gone; }

int tmx_hid_rotation_max(const struct tmx_hid *h)
{
    CFTypeRef pid = IOHIDDeviceGetProperty(h->dev, CFSTR(kIOHIDProductIDKey));
    int value = 0;

    if (pid && CFGetTypeID(pid) == CFNumberGetTypeID())
        CFNumberGetValue(pid, kCFNumberIntType, &value);
    return value == PID_T150 ? 1080 : 900;
}
