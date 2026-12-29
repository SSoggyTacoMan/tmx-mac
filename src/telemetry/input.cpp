/*
 * The input half of the plugin: gives the game steering, pedals and buttons.
 *
 * Registered as a "semantical" device, whose inputs go straight to the game's
 * own actions. The game names joysticks by a memory address on macOS, so
 * bindings made in its menu do not survive a restart. These need no binding.
 *
 * The game calls everything below on its main thread.
 */
#include <cstdio>
#include <cstring>

#include "scssdk_input.h"

#include "ffb_settings.h"
#include "input.h"
#include "tmx_report.h"
#include "wheel_output.h"

namespace {

enum { STEERING, GAS, BRAKE, FIRST_ACTION, MAX_INPUTS = FIRST_ACTION + TMX_CONTROL_COUNT };

const double PEDAL_DEADZONE = 0.02;

struct Input {
    scs_log_t log;
    ffb_settings settings;
    int count;
    int input_of[TMX_CONTROL_COUNT]; /* which input a button drives, or -1 */
    float wheel; /* before softening */
    float now[MAX_INPUTS], sent[MAX_INPUTS];
    bool sent_any;
    int cursor;
};

Input in;

float pedal(uint16_t raw)
{
    const double v = (tmx_pedal_pressed(raw, true) - PEDAL_DEADZONE) / (1 - PEDAL_DEADZONE);

    return v > 0 ? static_cast<float>(v) : 0.0f;
}

/* Without a wheel everything is released, so an unplugged wheel cannot leave the gas on. */
void take_snapshot()
{
    tmx_input w;

    std::memset(in.now, 0, sizeof in.now);
    in.wheel = 0;
    if (!wheel_output_input(&w))
        return;
    in.wheel = static_cast<float>(w.steering / 32767.5 - 1);
    in.now[STEERING] = ffb_soften(in.wheel, in.settings.steering_softness);
    in.now[GAS] = ffb_soften(pedal(w.gas), in.settings.gas_softness);
    in.now[BRAKE] = ffb_soften(pedal(w.brake), in.settings.brake_softness);
    for (int i = 0; i < TMX_CONTROL_COUNT; i++) {
        const bool pressed = i < TMX_BUTTON_COUNT ? (w.buttons >> i & 1) != 0 : w.hat == (i - TMX_BUTTON_COUNT) * 2;

        if (pressed && in.input_of[i] >= 0)
            in.now[in.input_of[i]] = 1;
    }
}

SCSAPI_RESULT next_event(scs_input_event_t *const event, const scs_u32_t flags, const scs_context_t)
{
    if (flags & SCS_INPUT_EVENT_CALLBACK_FLAG_first_after_activation)
        in.sent_any = false;
    if (flags & SCS_INPUT_EVENT_CALLBACK_FLAG_first_in_frame) {
        take_snapshot();
        in.cursor = 0;
    }
    for (; in.cursor < in.count; in.cursor++) {
        const int i = in.cursor;

        if (in.sent_any && in.now[i] == in.sent[i])
            continue;
        in.sent[i] = in.now[i];
        event->input_index = static_cast<scs_u32_t>(i);
        if (i < FIRST_ACTION)
            event->value_float.value = in.now[i];
        else
            event->value_bool.value = in.now[i] != 0;
        in.cursor++;
        return SCS_RESULT_ok;
    }
    in.sent_any = true;
    return SCS_RESULT_not_found;
}

SCSAPI_VOID on_active(const scs_u8_t active, const scs_context_t)
{
    in.log(SCS_LOG_TYPE_message, active ? "[tmxffb] input active" : "[tmxffb] input not active");
}

} // namespace

void input_set_softness(const ffb_settings *s)
{
    in.settings.steering_softness = s->steering_softness;
    in.settings.gas_softness = s->gas_softness;
    in.settings.brake_softness = s->brake_softness;
}

void input_get_steering(float *wheel, float *sent)
{
    *wheel = in.wheel;
    *sent = in.now[STEERING];
}

SCSAPI_RESULT scs_input_init(const scs_u32_t version, const scs_input_init_params_t *const params)
{
    if (version != SCS_INPUT_VERSION_1_00)
        return SCS_RESULT_unsupported;
    const scs_input_init_params_v100_t *const p = static_cast<const scs_input_init_params_v100_t *>(params);
    scs_input_device_input_t inputs[MAX_INPUTS] = {};
    char path[1024];
    int bad_line;

    in = Input();
    in.log = p->common.log;
    in.settings = ffb_settings_default();
    if (ffb_settings_path(path, sizeof path))
        ffb_settings_load(&in.settings, path, &bad_line); /* the telemetry half reports bad lines */

    inputs[STEERING].name = "steering";
    inputs[GAS].name = "aforward";
    inputs[BRAKE].name = "abackward";
    for (int i = 0; i < FIRST_ACTION; i++)
        inputs[i].value_type = SCS_VALUE_TYPE_float;
    in.count = FIRST_ACTION;
    for (int i = 0; i < TMX_CONTROL_COUNT; i++) {
        const char *const action = in.settings.action[i];
        int k = 0;

        in.input_of[i] = -1;
        if (!*action)
            continue;
        while (k < in.count && std::strcmp(inputs[k].name, action) != 0) /* two buttons may share an action */
            k++;
        if (k < FIRST_ACTION)
            continue; /* a button cannot be an axis */
        if (k == in.count) {
            inputs[k].name = action;
            inputs[k].value_type = SCS_VALUE_TYPE_bool;
            in.count++;
        }
        in.input_of[i] = k;
    }
    for (int i = 0; i < in.count; i++)
        inputs[i].display_name = inputs[i].name;

    scs_input_device_t device = {};

    device.name = "tmx";
    device.display_name = "Thrustmaster TMX";
    device.type = SCS_INPUT_DEVICE_TYPE_semantical;
    device.input_count = static_cast<scs_u32_t>(in.count);
    device.inputs = inputs;
    device.input_active_callback = on_active;
    device.input_event_callback = next_event;
    if (p->register_device(&device) != SCS_RESULT_ok) {
        p->common.log(SCS_LOG_TYPE_error, "[tmxffb] the game refused the wheel as an input device");
        return SCS_RESULT_generic_error;
    }
    if (!wheel_output_start()) {
        p->common.log(SCS_LOG_TYPE_error, "[tmxffb] could not start reading the wheel");
        return SCS_RESULT_generic_error;
    }
    char text[128];

    std::snprintf(text, sizeof text, "[tmxffb] input ready: steering, gas, brake and %d actions", in.count - FIRST_ACTION);
    p->common.log(SCS_LOG_TYPE_message, text);
    return SCS_RESULT_ok;
}

SCSAPI_VOID scs_input_shutdown(void)
{
    wheel_output_stop();
}
