/* The C code the control panel is built on. */
#include "ffb_settings.h"
#include "tmx_hid.h"
#include "tmx_report.h"
#include "tmx_wheel.h"
#include "wheel_output.h"

/* Swift sees a C array of arrays as a tuple of tuples, so: */
static inline const char *settings_action(const struct ffb_settings *s, int control) { return s->action[control]; }
static inline void settings_set_action(struct ffb_settings *s, int control, const char *name)
{
    strlcpy(s->action[control], name, TMX_ACTION_LEN);
}
