#ifndef TMX_REPORT_H
#define TMX_REPORT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/*
 * Input report of the TMX in HID joystick mode (044F:B67F), as laid out by its
 * report descriptor. See docs/protocol.md. Confirmed on a real wheel, except
 * the third pedal, which this wheel does not have.
 */

#ifdef __cplusplus
extern "C" {
#endif

enum {
    TMX_REPORT_ID = 0x07,
    TMX_REPORT_LEN = 15, /* including the report ID */
    TMX_PEDAL_MAX = 1023,
    TMX_BUTTON_COUNT = 13,
    TMX_HAT_RELEASED = -1,
};

struct tmx_input {
    uint16_t steering; /* X, 0..65535 */
    uint16_t brake;    /* Y, left pedal, raw 0..1023 */
    uint16_t gas;      /* Rz, right pedal, raw 0..1023 */
    uint16_t clutch;   /* Slider, third pedal if there is one, raw 0..1023 */
    uint16_t buttons;  /* bit 0 = button 1 ... bit 12 = button 13 */
    int8_t hat;        /* 0 = up, then clockwise in 45 degree steps, or TMX_HAT_RELEASED */
};

enum tmx_report_status {
    TMX_REPORT_OK,
    TMX_REPORT_WRONG_LENGTH,
    TMX_REPORT_OTHER_ID,     /* a valid packet, but not an input report */
    TMX_REPORT_OUT_OF_RANGE, /* a pedal above 1023, so the layout is not what we expect */
};

/* Leaves *out alone unless it returns TMX_REPORT_OK. */
enum tmx_report_status tmx_report_decode(const uint8_t *report, size_t len, struct tmx_input *out);

const char *tmx_report_status_text(enum tmx_report_status s);

/* Degrees from centre for a given full rotation range. Right is positive. */
double tmx_steering_degrees(uint16_t steering, double range_degrees);

/* 0 = released, 1 = fully pressed. The TMX rests at maximum. */
double tmx_pedal_pressed(uint16_t raw, bool rests_at_max);

#ifdef __cplusplus
}
#endif

#endif
