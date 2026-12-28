#include "tmx_report.h"

static uint16_t le16(const uint8_t *p) { return (uint16_t)(p[0] | p[1] << 8); }

enum tmx_report_status tmx_report_decode(const uint8_t *report, size_t len, struct tmx_input *out)
{
    if (len == 0)
        return TMX_REPORT_WRONG_LENGTH;
    if (report[0] != TMX_REPORT_ID)
        return TMX_REPORT_OTHER_ID;
    if (len != TMX_REPORT_LEN)
        return TMX_REPORT_WRONG_LENGTH;

    const uint8_t hat = report[14] & 0x0f;
    const struct tmx_input in = {
        .steering = le16(report + 1),
        .brake = le16(report + 3),
        .gas = le16(report + 5),
        .clutch = le16(report + 7),
        .buttons = le16(report + 11) & ((1u << TMX_BUTTON_COUNT) - 1),
        .hat = hat <= 7 ? (int8_t)hat : TMX_HAT_RELEASED,
    };

    if (in.brake > TMX_PEDAL_MAX || in.gas > TMX_PEDAL_MAX || in.clutch > TMX_PEDAL_MAX)
        return TMX_REPORT_OUT_OF_RANGE;
    *out = in;
    return TMX_REPORT_OK;
}

const char *tmx_report_status_text(enum tmx_report_status s)
{
    switch (s) {
    case TMX_REPORT_OK: return "ok";
    case TMX_REPORT_WRONG_LENGTH: return "wrong length for an input report";
    case TMX_REPORT_OTHER_ID: return "not an input report";
    case TMX_REPORT_OUT_OF_RANGE: return "pedal value above 1023, unexpected layout";
    }
    return "?";
}

double tmx_steering_degrees(uint16_t steering, double range_degrees)
{
    return (steering / 65535.0 - 0.5) * range_degrees;
}

double tmx_pedal_pressed(uint16_t raw, bool rests_at_max)
{
    const double v = raw / (double)TMX_PEDAL_MAX;

    return rests_at_max ? 1.0 - v : v;
}
