#include "usb_decode.h"

static uint16_t le16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }

static void print_hex(FILE *out, const char *label, const uint8_t *p, size_t n)
{
    fprintf(out, "%s", label);
    for (size_t i = 0; i < n; i++)
        fprintf(out, " %02x", p[i]);
    fprintf(out, "\n");
}

static int check_endpoints(FILE *out, int interface, int expected, int found)
{
    if (interface < 0 || expected == found)
        return 0;
    fprintf(out, "PROBLEM interface %d announces %d endpoints but has %d\n", interface, expected, found);
    return 1;
}

int usb_decode_configuration(FILE *out, const uint8_t *d, size_t len)
{
    static const char *const xfer[] = {"control", "isochronous", "bulk", "interrupt"};
    int problems = 0, interfaces = 0, interface = -1, want_endpoints = 0, endpoints = 0;

    print_hex(out, "raw:", d, len);
    if (len < 9 || d[0] < 9 || d[1] != 0x02) {
        fprintf(out, "PROBLEM does not start with a configuration descriptor\n");
        return 1;
    }
    if (le16(d + 2) != len) {
        fprintf(out, "PROBLEM totalLength says %u bytes, got %zu\n", le16(d + 2), len);
        problems++;
    }
    for (size_t off = 0; off < len;) {
        const uint8_t *p = d + off;
        size_t n = p[0];

        if (n < 2 || off + n > len) {
            fprintf(out, "PROBLEM malformed descriptor at offset %zu\n", off);
            return problems + 1;
        }
        if (p[1] == 0x02 && n >= 9) {
            fprintf(out, "CONFIGURATION value=%u interfaces=%u totalLength=%u attributes=0x%02x%s%s maxPower=%u mA\n",
                    p[5], p[4], le16(p + 2), p[7], p[7] & 0x40 ? " self-powered" : "",
                    p[7] & 0x20 ? " remote-wakeup" : "", p[8] * 2);
        } else if (p[1] == 0x04 && n >= 9) {
            problems += check_endpoints(out, interface, want_endpoints, endpoints);
            interfaces += p[3] == 0;
            interface = p[2];
            want_endpoints = p[4];
            endpoints = 0;
            fprintf(out, "  INTERFACE number=%u alt=%u endpoints=%u class=0x%02x subclass=0x%02x protocol=0x%02x iInterface=%u\n",
                    p[2], p[3], p[4], p[5], p[6], p[7], p[8]);
        } else if (p[1] == 0x05 && n >= 7) {
            endpoints++;
            fprintf(out, "    ENDPOINT address=0x%02x (%s) type=%s maxPacket=%u bInterval=%u\n", p[2],
                    p[2] & 0x80 ? "IN" : "OUT", xfer[p[3] & 3], le16(p + 4) & 0x7ff, p[6]);
        } else if (p[1] == 0x21 && n >= 9) {
            fprintf(out, "    HID bcdHID=0x%04x descriptors=%u reportDescriptorLength=%u\n", le16(p + 2), p[5],
                    le16(p + 7));
        } else {
            print_hex(out, "    OTHER", p, n);
        }
        off += n;
    }
    problems += check_endpoints(out, interface, want_endpoints, endpoints);
    if (interfaces != d[4]) {
        fprintf(out, "PROBLEM configuration announces %u interfaces but has %d\n", d[4], interfaces);
        problems++;
    }
    return problems;
}
