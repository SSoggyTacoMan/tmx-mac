#ifndef TMXFFB_INPUT_H
#define TMXFFB_INPUT_H

/* The part of the settings that the input half can change while the game runs. Main thread only. */
void input_set_softness(float softness);

/* Where the wheel is, and what the game was told, both -1..1. Zero without a wheel. */
void input_get_steering(float *wheel, float *sent);

#endif
