/* Checks the B67F decoder against report fixtures and against the report descriptor itself. */
#include <stdlib.h>

#include "check.h"
#include "hex.h"
#include "tmx_report.h"

static char *trim(char *s)
{
    s += strspn(s, " \t");
    s[strcspn(s, "\r\n")] = '\0';
    return s;
}

static void test_fixtures(void)
{
    static const char *const names[] = {"OK", "WRONG_LENGTH", "OTHER_ID", "OUT_OF_RANGE"};
    FILE *f = fopen("tests/fixtures/b67f_reports.txt", "r");
    char line[256];
    int n = 0;

    CHECK(f != NULL);
    while (f && fgets(line, sizeof line, f)) {
        uint8_t b[64];
        size_t len = 0;
        struct tmx_input in = {.steering = 0xdead};

        if (line[0] == '#')
            continue;
        strtok(line, "|");
        CHECK(hex_parse(strtok(NULL, "|"), b, sizeof b, &len));
        char *want = trim(strtok(NULL, "|"));
        enum tmx_report_status s = tmx_report_decode(b, len, &in);
        char got[80];

        if (s == TMX_REPORT_OK) {
            snprintf(got, sizeof got, "%u %u %u %u 0x%04x %d", in.steering, in.brake, in.gas, in.clutch, in.buttons,
                     in.hat);
        } else {
            snprintf(got, sizeof got, "%s", names[s]);
            CHECK(in.steering == 0xdead); /* output untouched on error */
        }
        CHECK(!strcmp(got, want));
        if (strcmp(got, want))
            fprintf(stderr, "  got \"%s\", wanted \"%s\"\n", got, want);
        n++;
    }
    CHECK(n == 32);
    if (f)
        fclose(f);
}

struct field {
    unsigned page, usage, bit, bits;
    unsigned max;
};

/* Just enough HID parsing to list the data fields of input report 7. */
static int parse_fields(const uint8_t *d, size_t len, struct field *out, unsigned *report_bits)
{
    unsigned page = 0, usage = 0, size = 0, count = 0, id = 0, max = 0, bit = 8;
    int n = 0;

    for (size_t i = 0; i < len;) {
        const unsigned size_code = d[i] & 3, bytes = size_code == 3 ? 4 : size_code, item = d[i] & 0xfc;
        unsigned v = 0;

        for (unsigned k = 0; k < bytes; k++)
            v |= (unsigned)d[i + 1 + k] << 8 * k;
        i += 1 + bytes;
        switch (item) {
        case 0x04: page = v; break;
        case 0x24: max = v; break;
        case 0x74: size = v; break;
        case 0x94: count = v; break;
        case 0x84: id = v; break;
        case 0x08: case 0x18: usage = v; break; /* usage, usage minimum */
        case 0x80:
            if (id == TMX_REPORT_ID) {
                if (!(v & 1))
                    out[n++] = (struct field){page, usage, bit, size * count, max};
                bit += size * count;
            }
            break;
        }
    }
    *report_bits = bit;
    return n;
}

static void test_layout_matches_descriptor(void)
{
    FILE *f = fopen("tests/fixtures/b67f_report_descriptor.txt", "r");
    char line[256], hex[1024] = "";
    uint8_t d[256];
    size_t len = 0;
    struct field fields[16];
    unsigned bits;

    CHECK(f != NULL);
    while (f && fgets(line, sizeof line, f))
        if (line[0] != '#')
            strcat(hex, line);
    if (f)
        fclose(f);
    CHECK(hex_parse(hex, d, sizeof d, &len) && len == 130);

    int n = parse_fields(d, len, fields, &bits);

    CHECK(n == 6);
    CHECK(bits == TMX_REPORT_LEN * 8);
    static const struct field expected[6] = {
        {1, 0x30, 8, 16, 65535}, {1, 0x31, 24, 16, 1023}, {1, 0x35, 40, 16, 1023},
        {1, 0x36, 56, 16, 1023}, {9, 1, 88, 13, 1},       {1, 0x39, 112, 4, 7},
    };
    CHECK(n == 6 && !memcmp(fields, expected, sizeof expected));

    /* Set one field at a time at the descriptor's position and see that only it changes. */
    for (int i = 0; i < n; i++) {
        uint8_t r[TMX_REPORT_LEN] = {TMX_REPORT_ID, [14] = 0x0f};
        struct tmx_input in;
        const unsigned value = i == 4 ? 0x1555 : i == 5 ? 5 : 0x2a5;

        r[fields[i].bit / 8] = (uint8_t)value;
        if (fields[i].bits > 8)
            r[fields[i].bit / 8 + 1] = (uint8_t)(value >> 8);
        CHECK(tmx_report_decode(r, sizeof r, &in) == TMX_REPORT_OK);
        CHECK(in.steering == (i == 0 ? value : 0));
        CHECK(in.brake == (i == 1 ? value : 0));
        CHECK(in.gas == (i == 2 ? value : 0));
        CHECK(in.clutch == (i == 3 ? value : 0));
        CHECK(in.buttons == (i == 4 ? value : 0));
        CHECK(in.hat == (i == 5 ? (int)value : TMX_HAT_RELEASED));
    }
}

static void test_conversions(void)
{
    struct tmx_input in;

    CHECK_NEAR(tmx_steering_degrees(0, 900), -450, 1e-9);
    CHECK_NEAR(tmx_steering_degrees(65535, 900), 450, 1e-9);
    CHECK_NEAR(tmx_steering_degrees(32768, 900), 0, 0.01);
    CHECK_NEAR(tmx_pedal_pressed(1023, true), 0, 1e-9);
    CHECK_NEAR(tmx_pedal_pressed(0, true), 1, 1e-9);
    CHECK_NEAR(tmx_pedal_pressed(1023, false), 1, 1e-9);
    CHECK(tmx_report_decode(NULL, 0, &in) == TMX_REPORT_WRONG_LENGTH);
}

int main(void)
{
    test_fixtures();
    test_layout_matches_descriptor();
    test_conversions();
    return check_report("report");
}
