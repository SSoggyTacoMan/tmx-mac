/*
 * tmx-decode - decode B67F input reports given as hex, one per line.
 * Works on text only. It does not talk to any device.
 */
#include <stdio.h>
#include <string.h>

#include "hex.h"
#include "tmx_report.h"

static int decode_line(const char *line)
{
    uint8_t b[64];
    size_t n;
    struct tmx_input in;

    if (!hex_parse(line, b, sizeof b, &n)) {
        printf("not hex bytes: %s\n", line);
        return 1;
    }
    enum tmx_report_status s = tmx_report_decode(b, n, &in);

    if (s != TMX_REPORT_OK) {
        printf("%s (id 0x%02x, %zu bytes)\n", tmx_report_status_text(s), b[0], n);
        return 1;
    }
    printf("steering=%5u (%+6.1f of 900 deg) brake=%4u gas=%4u clutch=%4u hat=%2d buttons=", in.steering,
           tmx_steering_degrees(in.steering, 900), in.brake, in.gas, in.clutch, in.hat);
    for (int i = 0; i < TMX_BUTTON_COUNT; i++)
        if (in.buttons >> i & 1)
            printf("%d ", i + 1);
    printf("%s\n", in.buttons ? "" : "none");
    return 0;
}

int main(int argc, char **argv)
{
    char line[512];
    int bad = 0;

    if (argc > 1 && !strcmp(argv[1], "--help")) {
        printf("usage: tmx-decode \"07 90 82 ...\" [...]   or pipe one report per line, '#' starts a comment\n");
        return 0;
    }
    for (int i = 1; i < argc; i++)
        bad |= decode_line(argv[i]);
    while (argc == 1 && fgets(line, sizeof line, stdin)) {
        line[strcspn(line, "#\r\n")] = '\0';
        if (line[strspn(line, " \t")])
            bad |= decode_line(line);
    }
    return bad;
}
