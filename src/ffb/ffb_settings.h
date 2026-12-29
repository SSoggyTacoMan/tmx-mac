#ifndef FFB_SETTINGS_H
#define FFB_SETTINGS_H

#include <stdbool.h>
#include <stddef.h>

#include "ffb_model.h"

/*
 * Settings as text: "name = value" per line, '#' starts a comment. Names are
 * the fields of struct ffb_config, "strength", which scales everything, and the
 * wheel's buttons, whose values are names of game actions or "none".
 */

#ifdef __cplusplus
extern "C" {
#endif

enum { TMX_CONTROL_COUNT = 17, TMX_ACTION_LEN = 16 }; /* buttons 1-13, then d-pad up, right, down, left */

struct ffb_settings {
    struct ffb_config config;
    float strength; /* 0..1, 0 = no force feedback */
    float steering_softness; /* 0 = the truck follows the wheel exactly, 1 = very soft around the centre */
    float gas_softness, brake_softness; /* the same for the pedals: 1 = very soft at the start */
    float rotation;          /* degrees, lock to lock, 270 to 900 */
    float log_every;         /* seconds between lines in the game log while driving */
    char action[TMX_CONTROL_COUNT][TMX_ACTION_LEN]; /* empty = none */
};

struct ffb_settings ffb_settings_default(void);

/*
 * Applies the text on top of *s. Lines it does not understand are skipped; the
 * number of the first one is returned, or 0 if everything was fine.
 */
int ffb_settings_parse(struct ffb_settings *s, const char *text);

/*
 * What the game is told for a position of the wheel (-1..1) or a pedal (0..1).
 * Less around zero, and full stays full.
 */
float ffb_soften(float position, float softness);

/* Where the file is: $TMXFFB_SETTINGS, or below the home folder. False if there is no place for it. */
bool ffb_settings_path(char *buf, size_t size);

/* Defaults plus the file. Returns false if it cannot be read. *bad_line is as in ffb_settings_parse. */
bool ffb_settings_load(struct ffb_settings *s, const char *path, int *bad_line);

/* Writes the settings in the format above. Returns false if it does not fit. */
bool ffb_settings_format(const struct ffb_settings *s, char *buf, size_t size);

#ifdef __cplusplus
}
#endif

#endif
