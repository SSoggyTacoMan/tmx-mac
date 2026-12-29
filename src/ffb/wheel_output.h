#ifndef WHEEL_OUTPUT_H
#define WHEEL_OUTPUT_H

#include <stdbool.h>

#include "ffb_model.h"
#include "tmx_report.h"

/*
 * Reads the wheel and sends it force commands, on a thread of its own, so a slow USB
 * transfer never delays the game and a hanging game never leaves a force on.
 * Finds the wheel when it is plugged in later, and again after a replug. Waits
 * while another program on this Mac is sending forces (wheel_lock.h).
 *
 * All functions are for one caller thread. The first start opens the wheel, the
 * last stop releases it.
 */

#ifdef __cplusplus
extern "C" {
#endif

/* A positive level turned this wheel left: captures/ffb/measure_1.txt. */
#define TMX_FORCE_SIGN (-1)

bool wheel_output_start(void);
/* Lock to lock, 270 to 900, or 1080 on a T150. Takes effect at once. 900 until set. */
void wheel_output_set_rotation(int degrees);

void wheel_output_submit(struct ffb_command c); /* expires after FFB_STALE_AFTER_S */
void wheel_output_zero(void);
bool wheel_output_connected(void);

/* The newest input. False if there is no wheel, then *in is left alone. */
bool wheel_output_input(struct tmx_input *in);

void wheel_output_stop(void); /* the last one ends all forces, and returns when that is done */

#ifdef __cplusplus
}
#endif

#endif
