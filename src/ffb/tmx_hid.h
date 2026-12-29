#ifndef TMX_HID_H
#define TMX_HID_H

#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/*
 * Access to a TMX (044F:B67F) or T150 (044F:B677) in HID mode through IOKit. Always opened
 * shared, never seized, so ETS2 keeps reading the wheel. Needs no root.
 */

#ifdef __cplusplus
extern "C" {
#endif

struct tmx_hid; /* one open wheel */

/* NULL if there is not exactly one TMX in HID mode, or it cannot be opened. */
struct tmx_hid *tmx_hid_open(void);
void tmx_hid_close(struct tmx_hid *h);

/* Matches tmx_write in tmx_wheel.h, with a struct tmx_hid as context. */
bool tmx_hid_write(void *h, const uint8_t *packet, size_t len);

/* Asks for the current input report. Returns its length, or 0. */
size_t tmx_hid_read_now(struct tmx_hid *h, uint8_t *buf, size_t cap);

typedef void (*tmx_hid_report)(void *ctx, const uint8_t *report, size_t len);

/* Delivers input reports while the current thread runs its run loop. NULL ends it. */
void tmx_hid_listen(struct tmx_hid *h, tmx_hid_report cb, void *ctx);

/* How far this wheel can turn, lock to lock: 900 degrees for a TMX, 1080 for a T150. */
int tmx_hid_rotation_max(const struct tmx_hid *h);

bool tmx_hid_gone(const struct tmx_hid *h); /* only updated while listening */

#ifdef __cplusplus
}
#endif

#endif
