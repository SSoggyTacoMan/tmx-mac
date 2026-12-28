/*
 * usb_descriptors - print the USB descriptors of an attached device (task T2).
 *
 * Read-only by design: it never calls USBDeviceOpen, never selects a
 * configuration and never issues a control transfer of its own. It asks IOKit
 * for the configuration descriptor and reads the rest from the I/O Registry,
 * so it also works while another process (Steam) owns the device.
 *
 * Build: make build/usb_descriptors
 * Run:   build/usb_descriptors [--vid 0x044f] [--pid 0xb67e]
 *        build/usb_descriptors --decode <configuration descriptor as hex>
 */
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/usb/IOUSBLib.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "hex.h"
#include "usb_decode.h"

static bool registry_u32(io_service_t s, CFStringRef key, uint32_t *out)
{
    CFTypeRef v = IORegistryEntryCreateCFProperty(s, key, kCFAllocatorDefault, 0);
    bool ok = v && CFGetTypeID(v) == CFNumberGetTypeID() && CFNumberGetValue(v, kCFNumberSInt32Type, out);

    if (v)
        CFRelease(v);
    return ok;
}

static void print_registry_string(io_service_t s, CFStringRef key, const char *label)
{
    char buf[256];
    CFTypeRef v = IORegistryEntryCreateCFProperty(s, key, kCFAllocatorDefault, 0);

    if (v && CFGetTypeID(v) == CFStringGetTypeID() && CFStringGetCString(v, buf, sizeof buf, kCFStringEncodingUTF8))
        printf("%s: %s\n", label, buf);
    if (v)
        CFRelease(v);
}

static void print_device(io_service_t s)
{
    static const struct { CFStringRef key; const char *label; int width; } fields[] = {
        {CFSTR("idVendor"), "idVendor", 4},           {CFSTR("idProduct"), "idProduct", 4},
        {CFSTR("bcdDevice"), "bcdDevice", 4},         {CFSTR("bcdUSB"), "bcdUSB", 4},
        {CFSTR("bDeviceClass"), "bDeviceClass", 2},   {CFSTR("bDeviceSubClass"), "bDeviceSubClass", 2},
        {CFSTR("bDeviceProtocol"), "bDeviceProtocol", 2}, {CFSTR("bMaxPacketSize0"), "bMaxPacketSize0", 2},
        {CFSTR("iManufacturer"), "iManufacturer", 2}, {CFSTR("iProduct"), "iProduct", 2},
        {CFSTR("iSerialNumber"), "iSerialNumber", 2}, {CFSTR("bNumConfigurations"), "bNumConfigurations", 2},
    };
    IOCFPlugInInterface **plugin = NULL;
    IOUSBDeviceInterface **dev = NULL;
    SInt32 score;
    uint32_t v;

    printf("== DEVICE\n");
    for (size_t i = 0; i < sizeof fields / sizeof *fields; i++)
        if (registry_u32(s, fields[i].key, &v))
            printf("%s: 0x%0*x\n", fields[i].label, fields[i].width, v);
    print_registry_string(s, CFSTR("USB Vendor Name"), "manufacturer string");
    print_registry_string(s, CFSTR("USB Product Name"), "product string");
    print_registry_string(s, CFSTR("UsbExclusiveOwner"), "exclusive owner");
    printf("(serial number string is deliberately not printed)\n");

    if (IOCreatePlugInInterfaceForService(s, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &plugin, &score) ||
        !plugin) {
        printf("no IOUSBLib interface for this device\n");
        return;
    }
    (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), (LPVOID *)&dev);
    IODestroyPlugInInterface(plugin);
    if (!dev)
        return;

    UInt8 count = 0;
    (*dev)->GetNumberOfConfigurations(dev, &count);
    for (UInt8 i = 0; i < count; i++) {
        IOUSBConfigurationDescriptorPtr cfg = NULL;
        IOReturn r = (*dev)->GetConfigurationDescriptorPtr(dev, i, &cfg);

        printf("== CONFIGURATION index %u\n", i);
        if (r == kIOReturnSuccess && cfg)
            usb_decode_configuration(stdout, (const uint8_t *)cfg, USBToHostWord(cfg->wTotalLength));
        else
            printf("GetConfigurationDescriptorPtr failed: 0x%08x\n", r);
    }
    (*dev)->Release(dev);
}

static int decode_hex(const char *s)
{
    uint8_t buf[1024];
    size_t n;

    if (!hex_parse(s, buf, sizeof buf, &n)) {
        fprintf(stderr, "not a list of hex bytes (at most %zu)\n", sizeof buf);
        return 2;
    }
    return usb_decode_configuration(stdout, buf, n) ? 1 : 0;
}

int main(int argc, char **argv)
{
    long vid = 0x044f, pid = -1;
    int found = 0;
    io_iterator_t it;
    io_service_t s;

    for (int i = 1; i < argc; i++) {
        if (i + 1 < argc && !strcmp(argv[i], "--vid"))
            vid = strtol(argv[++i], NULL, 0);
        else if (i + 1 < argc && !strcmp(argv[i], "--pid"))
            pid = strtol(argv[++i], NULL, 0);
        else if (i + 1 < argc && !strcmp(argv[i], "--decode"))
            return decode_hex(argv[i + 1]);
        else {
            fprintf(stderr, "usage: %s [--vid N] [--pid N] | --decode HEX\n", argv[0]);
            return 2;
        }
    }

    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &it))
        return 2;
    while ((s = IOIteratorNext(it))) {
        uint32_t v = 0, p = 0;

        registry_u32(s, CFSTR("idVendor"), &v);
        registry_u32(s, CFSTR("idProduct"), &p);
        if ((long)v == vid && (pid < 0 || (long)p == pid)) {
            print_device(s);
            found++;
        }
        IOObjectRelease(s);
    }
    IOObjectRelease(it);
    if (!found)
        fprintf(stderr, "no attached USB device with vendor 0x%04lx%s\n", vid, pid < 0 ? "" : " and that product");
    return found ? 0 : 1;
}
