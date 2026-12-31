#include <stdlib.h>

#include "check.h"
#include "hex.h"
#include "usb_decode.h"

static char *output;

static int decode(const char *hex)
{
    uint8_t b[256];
    size_t len = 0, size;

    CHECK(hex_parse(hex, b, sizeof b, &len));
    free(output);
    FILE *out = open_memstream(&output, &size);
    int problems = usb_decode_configuration(out, b, len);

    fclose(out);
    return problems;
}

static void test_real_descriptors(void)
{
    static const struct { const char *mode, *lines[5]; } expected[] = {
        {"b67e",
         {"INTERFACE number=0 alt=0 endpoints=2 class=0xff subclass=0x47 protocol=0xd0 iInterface=0",
          "ENDPOINT address=0x01 (OUT) type=interrupt maxPacket=64 bInterval=4",
          "ENDPOINT address=0x81 (IN) type=interrupt maxPacket=64 bInterval=4"}},
        {"b65d",
         {"class=0x03 subclass=0x00 protocol=0x00", "HID bcdHID=0x0100 descriptors=1 reportDescriptorLength=151",
          "ENDPOINT address=0x82 (IN) type=interrupt maxPacket=64 bInterval=2"}},
        {"b67f",
         {"class=0x03 subclass=0x00 protocol=0x00", "HID bcdHID=0x0111 descriptors=1 reportDescriptorLength=130",
          "ENDPOINT address=0x82 (IN) type=interrupt maxPacket=64 bInterval=2",
          "ENDPOINT address=0x01 (OUT) type=interrupt maxPacket=64 bInterval=4"}},
    };
    FILE *f = fopen("tests/fixtures/config_descriptors.txt", "r");
    char line[512];
    int n = 0;

    CHECK(f != NULL);
    while (f && n < 3 && fgets(line, sizeof line, f)) {
        if (line[0] == '#')
            continue;
        CHECK(!strncmp(line, expected[n].mode, 4));
        CHECK(decode(strchr(line, '|') + 1) == 0);
        CHECK_CONTAINS(output, "CONFIGURATION value=1 interfaces=1");
        CHECK_CONTAINS(output, "attributes=0xe0 self-powered remote-wakeup maxPower=100 mA");
        for (int i = 0; expected[n].lines[i]; i++)
            CHECK_CONTAINS(output, expected[n].lines[i]);
        n++;
    }
    CHECK(n == 3);
    if (f)
        fclose(f);
}

static void test_problems(void)
{
    CHECK(decode("04 03 09 04") == 1); /* a string descriptor */
    CHECK_CONTAINS(output, "does not start with a configuration");
    CHECK(decode("08 02 09 00 00 01 00 80 32") == 1); /* short configuration header */
    CHECK_CONTAINS(output, "does not start with a configuration");
    CHECK(decode("09 03 09 00 00 01 00 80 32") == 1); /* wrong descriptor type */
    CHECK_CONTAINS(output, "does not start with a configuration");
    CHECK(decode("09 02 09 00 00 01 00 80") == 1); /* cut off */
    CHECK(decode("09 02 09 00 00 01 00 80 32") == 0);
    CHECK(decode("09 02 20 00 00 01 00 80 32") == 1);
    CHECK_CONTAINS(output, "totalLength says 32 bytes, got 9");
    CHECK(decode("09 02 0b 00 00 01 00 80 32 00 04") == 1); /* zero length would loop forever */
    CHECK_CONTAINS(output, "malformed descriptor at offset 9");
    CHECK(decode("09 02 0b 00 00 01 00 80 32 09 04") == 1); /* runs past the end */
    CHECK(decode("09 02 0a 00 00 01 00 80 32 09") == 1);
    CHECK(decode("09 02 09 00 01 01 00 80 32") == 1);
    CHECK_CONTAINS(output, "announces 1 interfaces but has 0");
    CHECK(decode("09 02 12 00 01 01 00 80 32 09 04 00 00 02 ff 47 d0 00") == 1);
    CHECK_CONTAINS(output, "interface 0 announces 2 endpoints but has 0");
}

static void test_alternate_settings_and_unknown(void)
{
    /* one interface with two settings, the second with an isochronous endpoint, then an unknown descriptor */
    CHECK(decode("09 02 26 00 01 01 00 80 32"
                 "09 04 01 00 00 ff 47 d0 00"
                 "09 04 01 01 01 ff 47 d0 00"
                 "07 05 83 01 c0 18 01"
                 "04 ff aa bb") == 0);
    CHECK_CONTAINS(output, "alt=1 endpoints=1");
    CHECK_CONTAINS(output, "type=isochronous maxPacket=192");
    CHECK_CONTAINS(output, "OTHER 04 ff aa bb");
}

static void test_control_and_bulk_endpoints(void)
{
    CHECK(decode("09 02 20 00 01 01 00 80 32"
                 "09 04 00 00 02 ff 47 d0 00"
                 "07 05 02 00 40 00 00"
                 "07 05 81 02 00 02 00") == 0);
    CHECK_CONTAINS(output, "ENDPOINT address=0x02 (OUT) type=control maxPacket=64 bInterval=0");
    CHECK_CONTAINS(output, "ENDPOINT address=0x81 (IN) type=bulk maxPacket=512 bInterval=0");
}

static void test_hex(void)
{
    uint8_t b[3];
    size_t n;

    CHECK(hex_parse("0aFf", b, 2, &n) && n == 2 && b[0] == 0x0a && b[1] == 0xff);
    CHECK(hex_parse(" 0a\n\tFF ", b, 2, &n) && n == 2);
    CHECK(!hex_parse("", b, 2, &n));
    CHECK(!hex_parse("0", b, 2, &n));
    CHECK(!hex_parse("0a f", b, 2, &n));
    CHECK(!hex_parse("0a zz", b, 2, &n));
    CHECK(!hex_parse("0x0a", b, 2, &n));
    CHECK(!hex_parse(" \t\r\n\v\f", b, 2, &n));
    CHECK(!hex_parse("0 0", b, 2, &n));
    CHECK(!hex_parse("00", b, 0, &n));
    b[2] = 0xa5;
    CHECK(!hex_parse("01 02 03", b, 2, &n));
    CHECK(b[2] == 0xa5); /* A rejected byte must not overflow the supplied capacity. */
}

int main(void)
{
    test_real_descriptors();
    test_problems();
    test_alternate_settings_and_unknown();
    test_control_and_bulk_endpoints();
    test_hex();
    free(output);
    return check_report("usb_decode");
}
