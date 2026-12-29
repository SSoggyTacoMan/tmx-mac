#ifndef TMXFFB_INPUT_H
#define TMXFFB_INPUT_H

#include "ffb_settings.h"

/* Takes over what can change while the game runs: everything but the buttons. Main thread only. */
void input_apply_settings(const ffb_settings *s);

/* Where the wheel is, and what the game was told, both -1..1. Zero without a wheel. */
void input_get_steering(float *wheel, float *sent);

#endif
