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

static void check_decode_error(const uint8_t *report, size_t len, enum tmx_report_status want)
{
    const struct tmx_input original = {
        .steering = 0xdead, .brake = 1, .gas = 2, .clutch = 3, .buttons = 4, .hat = 5,
    };
    struct tmx_input in = original;

    CHECK(tmx_report_decode(report, len, &in) == want);
    CHECK(in.steering == original.steering && in.brake == original.brake && in.gas == original.gas &&
          in.clutch == original.clutch && in.buttons == original.buttons && in.hat == original.hat);
}

static void test_decode_errors(void)
{
    uint8_t r[TMX_REPORT_LEN] = {
        TMX_REPORT_ID, [3] = 0xff, [4] = 0x03, [5] = 0xff, [6] = 0x03,
        [7] = 0xff, [8] = 0x03, [14] = 0x0f,
    };

    check_decode_error(NULL, 0, TMX_REPORT_WRONG_LENGTH);
    for (size_t len = 1; len < sizeof r; len++)
        check_decode_error(r, len, TMX_REPORT_WRONG_LENGTH);
    r[0] = 0;
    check_decode_error(r, sizeof r, TMX_REPORT_OTHER_ID);
    r[0] = TMX_REPORT_ID;

    for (unsigned pedal = 0; pedal < 3; pedal++) {
        const unsigned offset = 3 + 2 * pedal;

        r[offset] = 0x00;
        r[offset + 1] = 0x04; /* 1024, one above the pedal maximum. */
        check_decode_error(r, sizeof r, TMX_REPORT_OUT_OF_RANGE);
        r[offset] = 0xff;
        r[offset + 1] = 0x03;
    }
}

static void test_decode_bit_fields(void)
{
    uint8_t r[TMX_REPORT_LEN] = {TMX_REPORT_ID, [11] = 0xff, [12] = 0xff, [14] = 0x0f};
    struct tmx_input in;

    CHECK(tmx_report_decode(r, sizeof r, &in) == TMX_REPORT_OK);
    CHECK(in.buttons == (1u << TMX_BUTTON_COUNT) - 1);
    for (unsigned hat = 0; hat < 16; hat++) {
        r[14] = (uint8_t)(0xa0 | hat); /* The high nibble is padding. */
        CHECK(tmx_report_decode(r, sizeof r, &in) == TMX_REPORT_OK);
        CHECK(in.hat == (hat <= 7 ? (int)hat : TMX_HAT_RELEASED));
    }
}

static void test_conversions(void)
{
    CHECK_NEAR(tmx_steering_degrees(0, 900), -450, 1e-9);
    CHECK_NEAR(tmx_steering_degrees(65535, 900), 450, 1e-9);
    CHECK_NEAR(tmx_steering_degrees(32768, 900), 0, 0.01);
    CHECK_NEAR(tmx_pedal_pressed(1023, true), 0, 1e-9);
    CHECK_NEAR(tmx_pedal_pressed(0, true), 1, 1e-9);
    CHECK_NEAR(tmx_pedal_pressed(1023, false), 1, 1e-9);
}

int main(void)
{
    test_fixtures();
    test_layout_matches_descriptor();
    test_decode_errors();
    test_decode_bit_fields();
    test_conversions();
    return check_report("report");
}
