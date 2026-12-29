#include "ffb_settings.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const struct {
    const char *name, *help;
    size_t offset;
} fields[] = {
#define FIELD(f, help) {#f, help, offsetof(struct ffb_settings, config.f)}
    {"strength", "everything at once, 0 to 1. 0 turns force feedback off", offsetof(struct ffb_settings, strength)},
    {"steering_softness", "0 = truck follows the wheel exactly, up to 1 = very soft around the centre",
     offsetof(struct ffb_settings, steering_softness)},
    {"gas_softness", "the same for the gas pedal", offsetof(struct ffb_settings, gas_softness)},
    {"brake_softness", "the same for the brake pedal", offsetof(struct ffb_settings, brake_softness)},
    {"rotation", "how far the wheel turns, lock to lock, 270 to 900 degrees", offsetof(struct ffb_settings, rotation)},
    FIELD(spring_standstill, "pull to the centre when standing still"),
    FIELD(spring_fast, "pull to the centre at high speed"),
    FIELD(damper_standstill, "heaviness when standing still"),
    FIELD(damper_fast, "heaviness at high speed"),
    FIELD(speed_scale, "how soon the high speed values take over, in m/s"),
    FIELD(lateral_gain, "push in corners, per m/s^2"),
    FIELD(bump_gain, "kick from bumps"),
    FIELD(bump_deadzone, "bumps smaller than this are ignored, in m/s"),
    FIELD(force_limit, "strongest corner push and bump together, at most 0.3"),
    FIELD(slew_per_s, "how fast that force may change, per second"),
    {"wheel_centre", "degrees at which the wheel is straight, -20 to 20", offsetof(struct ffb_settings, wheel_centre)},
    {"gas_released", "raw value of the gas pedal at rest, 0 to 1023", offsetof(struct ffb_settings, gas_released)},
    {"gas_pressed", "and pressed all the way", offsetof(struct ffb_settings, gas_pressed)},
    {"brake_released", "the same for the brake pedal", offsetof(struct ffb_settings, brake_released)},
    {"brake_pressed", "", offsetof(struct ffb_settings, brake_pressed)},
    {"log_every", "seconds between lines in the game log while driving", offsetof(struct ffb_settings, log_every)},
};
enum { UP_TO_ONE = 4 }; /* strength and the softnesses come first */
enum { FIELD_COUNT = sizeof fields / sizeof *fields };

static const struct {
    const char *name, *help, *action;
} controls[TMX_CONTROL_COUNT] = {
    {"button1", "left paddle", "geardown"},
    {"button2", "right paddle", "gearup"},
    {"button3", "X", "light"},
    {"button4", "", ""},
    {"button5", "A", "activate"},
    {"button6", "", ""},
    {"button7", "", ""},
    {"button8", "", ""},
    {"button9", "B", "engine"},
    {"button10", "Y", "parkingbrake"},
    {"button11", "", ""},
    {"button12", "", ""},
    {"button13", "", ""},
    {"dpad_up", "", "camcycle"},
    {"dpad_right", "", "rblinker"},
    {"dpad_down", "", "cruiectrl"},
    {"dpad_left", "", "lblinker"},
};

struct ffb_settings ffb_settings_default(void)
{
    struct ffb_settings s;

    memset(&s, 0, sizeof s); /* so that two of them can be compared with memcmp */
    s.config = ffb_config_default();
    s.strength = 1;
    s.rotation = 900;
    s.gas_released = s.brake_released = 1023;
    s.log_every = 1;
    for (int i = 0; i < TMX_CONTROL_COUNT; i++)
        strcpy(s.action[i], controls[i].action);
    return s;
}

float ffb_soften(float position, float softness)
{
    return position * (1 - softness) + position * position * position * softness;
}

static float limit(float v, float low, float high) { return v < low ? low : v > high ? high : v; }

float ffb_wheel_position(unsigned raw, float centre, float rotation)
{
    const float half = rotation / 2, c = limit(centre, -FFB_CENTRE_MAX, FFB_CENTRE_MAX);
    const float turned = ((float)raw / 32767.5f - 1) * half - c;

    return limit(turned / (turned < 0 ? half + c : half - c), -1, 1);
}

float ffb_pedal_position(unsigned raw, float released, float pressed)
{
    const float spare = 0.02f, least_travel = 200;

    if (!(fabsf(released - pressed) >= least_travel)) { /* nonsense, so as if never calibrated */
        released = 1023;
        pressed = 0;
    }
    return limit((((float)raw - released) / (pressed - released) - spare) / (1 - 2 * spare), 0, 1);
}

static bool set_number(struct ffb_settings *s, int field, const char *word)
{
    char *end;
    const float value = strtof(word, &end);

    const bool centre = fields[field].offset == offsetof(struct ffb_settings, wheel_centre);

    if (*end || !isfinite(value) || (centre ? fabsf(value) > FFB_CENTRE_MAX : value < 0) || (field < UP_TO_ONE && value > 1))
        return false;
    memcpy((char *)s + fields[field].offset, &value, sizeof value);
    return true;
}

static bool set_action(struct ffb_settings *s, int control, const char *word)
{
    if (strlen(word) >= TMX_ACTION_LEN || word[strspn(word, "abcdefghijklmnopqrstuvwxyz0123456789_")])
        return false;
    memset(s->action[control], 0, TMX_ACTION_LEN);
    if (strcmp(word, "none"))
        strcpy(s->action[control], word);
    return true;
}

static bool parse_line(struct ffb_settings *s, char *line)
{
    char name[32], word[32], extra;

    line[strcspn(line, "#\r")] = '\0';
    if (!line[strspn(line, " \t")])
        return true;
    if (sscanf(line, " %31[a-z0-9_] = %31s %c", name, word, &extra) != 2)
        return false;
    for (int i = 0; i < FIELD_COUNT; i++)
        if (!strcmp(name, fields[i].name))
            return set_number(s, i, word);
    for (int i = 0; i < TMX_CONTROL_COUNT; i++)
        if (!strcmp(name, controls[i].name))
            return set_action(s, i, word);
    return false;
}

int ffb_settings_parse(struct ffb_settings *s, const char *text)
{
    int bad = 0;

    for (int n = 1; *text; n++) {
        const size_t len = strcspn(text, "\n");
        char line[256];

        snprintf(line, sizeof line, "%.*s", (int)(len < sizeof line ? len : sizeof line - 1), text);
        if (!parse_line(s, line) && !bad)
            bad = n;
        text += len + (text[len] == '\n');
    }
    return bad;
}

bool ffb_settings_format(const struct ffb_settings *s, char *buf, size_t size)
{
    size_t used = (size_t)snprintf(buf, size, "# TMX force feedback. Changes apply within a second, also while driving.\n"
                                              "# Delete this file to get the defaults back.\n\n");

    for (int i = 0; i < FIELD_COUNT && used < size; i++) {
        float v;

        memcpy(&v, (const char *)s + fields[i].offset, sizeof v);
        used += (size_t)snprintf(buf + used, size - used, "%-18s = %-6g # %s\n", fields[i].name, (double)v, fields[i].help);
    }
    if (used < size)
        used += (size_t)snprintf(buf + used, size - used,
                                 "\n# Buttons. Values are names of game actions, as after \"mix\" in the game's\n"
                                 "# controls_osx.sii, or none. These need a restart of the game.\n\n");
    for (int i = 0; i < TMX_CONTROL_COUNT && used < size; i++)
        used += (size_t)snprintf(buf + used, size - used, "%-10s = %s%s%s\n", controls[i].name,
                                 *s->action[i] ? s->action[i] : "none", *controls[i].help ? " # " : "", controls[i].help);
    return used < size;
}

bool ffb_settings_path(char *buf, size_t size)
{
    const char *const custom = getenv("TMXFFB_SETTINGS"), *const home = getenv("HOME");
    const int n = custom ? snprintf(buf, size, "%s", custom)
                  : home ? snprintf(buf, size, "%s/Library/Application Support/tmxffb/settings.ini", home)
                         : -1;

    return n > 0 && (size_t)n < size && strchr(buf, '/');
}

bool ffb_settings_load(struct ffb_settings *s, const char *path, int *bad_line)
{
    char text[8192];
    FILE *f = fopen(path, "r");

    *s = ffb_settings_default();
    *bad_line = 0;
    if (!f)
        return false;
    text[fread(text, 1, sizeof text - 1, f)] = '\0';
    fclose(f);
    *bad_line = ffb_settings_parse(s, text);
    return true;
}
