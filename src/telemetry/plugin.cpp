/*
 * tmxffb - ETS2/ATS telemetry plugin for macOS (x86_64).
 *
 * Reads telemetry, runs the force model and hands the result to the wheel
 * output, which does all device access on a thread of its own.
 *
 * The game calls everything below on its main thread.
 */
#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstring>

#include <sys/stat.h>
#include <time.h>

#include "amtrucks/scssdk_ats.h"
#include "eurotrucks2/scssdk_eut2.h"
#include "eurotrucks2/scssdk_telemetry_eut2.h"
#include "scssdk_telemetry.h"

#include "ffb_model.h"
#include "ffb_settings.h"
#include "input.h"
#include "wheel_output.h"

namespace {

struct Plugin {
    scs_log_t log;
    ffb_settings settings;
    ffb_state model;
    ffb_input input;
    float game_steering; /* as the game understood the input */
    bool driving;
    bool have_time;
    scs_timestamp_t last_time; /* microseconds of unpaused simulation */

    char settings_path[1024];
    timespec settings_time;
    double last_check;
    bool wheel_connected;

    /* log output */
    float peak_force;
    double last_log;
};

Plugin g;

__attribute__((format(printf, 2, 3))) void log_line(scs_log_type_t type, const char *format, ...)
{
    char text[256] = "[tmxffb] ";
    const size_t prefix = std::strlen(text);
    va_list args;

    va_start(args, format);
    std::vsnprintf(text + prefix, sizeof text - prefix, format, args);
    va_end(args);
    if (g.log)
        g.log(type, text);
}

double now_seconds()
{
    return static_cast<double>(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) * 1e-9;
}

void stop_output()
{
    wheel_output_zero();
    ffb_model_reset(&g.model);
    g.have_time = false;
}

/* The settings that somebody other than the force model needs to know. */
void apply_settings()
{
    input_set_softness(g.settings.steering_softness);
    wheel_output_set_rotation(static_cast<int>(g.settings.rotation));
}

/* Creates the settings file on first use, and reads it again whenever it changes. */
void check_settings()
{
    struct stat st;
    char text[8192];
    int bad;

    if (!g.settings_path[0])
        return;
    if (stat(g.settings_path, &st) != 0) {
        const ffb_settings defaults = ffb_settings_default();

        if (std::memcmp(&g.settings, &defaults, sizeof defaults) != 0)
            log_line(SCS_LOG_TYPE_message, "settings file is gone, using the defaults");
        g.settings = defaults;
        apply_settings();
        if (!ffb_settings_format(&defaults, text, sizeof text))
            return;
        char *const slash = std::strrchr(g.settings_path, '/');

        *slash = '\0';
        mkdir(g.settings_path, 0755);
        *slash = '/';
        FILE *const created = std::fopen(g.settings_path, "wx");

        if (created) {
            std::fputs(text, created);
            std::fclose(created);
        }
        if (stat(g.settings_path, &st) == 0)
            g.settings_time = st.st_mtimespec;
        return;
    }
    if (st.st_mtimespec.tv_sec == g.settings_time.tv_sec && st.st_mtimespec.tv_nsec == g.settings_time.tv_nsec)
        return;
    if (!ffb_settings_load(&g.settings, g.settings_path, &bad))
        return;
    g.settings_time = st.st_mtimespec;
    apply_settings();
    if (bad)
        log_line(SCS_LOG_TYPE_warning, "settings: line %d is not understood and was skipped", bad);
    log_line(SCS_LOG_TYPE_message, "settings loaded, strength %.2f", static_cast<double>(g.settings.strength));
}

SCSAPI_VOID on_frame_start(const scs_event_t, const void *const info, const scs_context_t)
{
    const scs_telemetry_frame_start_t *const frame = static_cast<const scs_telemetry_frame_start_t *>(info);
    const scs_timestamp_t t = frame->paused_simulation_time;
    const bool restarted = (frame->flags & SCS_TELEMETRY_FRAME_START_FLAG_timer_restart) != 0;

    g.input.dt = g.have_time && !restarted && t > g.last_time ? static_cast<float>(t - g.last_time) * 1e-6f : 0.0f;
    g.last_time = t;
    g.have_time = true;
}

SCSAPI_VOID on_frame_end(const scs_event_t, const void *const, const scs_context_t)
{
    const double now = now_seconds();

    if (now - g.last_check >= 1.0) {
        g.last_check = now;
        check_settings();
        if (wheel_output_connected() != g.wheel_connected) {
            g.wheel_connected = !g.wheel_connected;
            log_line(SCS_LOG_TYPE_message, "wheel %s", g.wheel_connected ? "connected" : "not connected");
        }
    }
    if (!g.driving)
        return;
    ffb_command c = ffb_model_step(&g.settings.config, &g.model, &g.input);

    c.spring *= g.settings.strength;
    c.damper *= g.settings.strength;
    c.force *= g.settings.strength;
    wheel_output_submit(c);
    g.peak_force = std::fmax(g.peak_force, std::fabs(c.force));
    if (now - g.last_log >= static_cast<double>(g.settings.log_every)) {
        float wheel, sent;

        input_get_steering(&wheel, &sent);
        log_line(SCS_LOG_TYPE_message,
                 "speed=%.1f km/h wheel=%+.3f sent=%+.3f game=%+.3f steering=%+.3f lateral=%+.2f spring=%.2f damper=%.2f "
                 "force=%+.2f peak=%.2f",
                 g.input.speed * 3.6f, wheel, sent, g.game_steering, g.input.steering, g.input.lateral_accel, c.spring, c.damper, c.force,
                 g.peak_force);
        g.last_log = now;
        g.peak_force = 0;
    }
}

SCSAPI_VOID on_pause_change(const scs_event_t event, const void *const, const scs_context_t)
{
    stop_output();
    g.driving = event == SCS_TELEMETRY_EVENT_started;
    log_line(SCS_LOG_TYPE_message, "%s", g.driving ? "driving" : "paused, forces are zero");
}

SCSAPI_VOID store_float(const scs_string_t, const scs_u32_t, const scs_value_t *const value, const scs_context_t target)
{
    if (value && value->type == SCS_VALUE_TYPE_float)
        *static_cast<float *>(target) = value->value_float.value;
}

SCSAPI_VOID store_bool(const scs_string_t, const scs_u32_t, const scs_value_t *const value, const scs_context_t target)
{
    if (value && value->type == SCS_VALUE_TYPE_bool)
        *static_cast<bool *>(target) = value->value_bool.value != 0;
}

/* Vehicle space: X points right. */
SCSAPI_VOID store_x(const scs_string_t, const scs_u32_t, const scs_value_t *const value, const scs_context_t target)
{
    if (value && value->type == SCS_VALUE_TYPE_fvector)
        *static_cast<float *>(target) = value->value_fvector.x;
}

struct Channel {
    const char *name;
    scs_u32_t index;
    scs_value_type_t type;
    scs_telemetry_channel_callback_t store;
    void *target;
    bool required;
};

/* Wheels 0 and 1 are taken to be front left and front right. To be checked in the game. */
const Channel channels[] = {
    {SCS_TELEMETRY_TRUCK_CHANNEL_speed, SCS_U32_NIL, SCS_VALUE_TYPE_float, store_float, &g.input.speed, true},
    {SCS_TELEMETRY_TRUCK_CHANNEL_effective_steering, SCS_U32_NIL, SCS_VALUE_TYPE_float, store_float, &g.input.steering,
     false},
    {SCS_TELEMETRY_TRUCK_CHANNEL_input_steering, SCS_U32_NIL, SCS_VALUE_TYPE_float, store_float, &g.game_steering, false},
    {SCS_TELEMETRY_TRUCK_CHANNEL_local_linear_acceleration, SCS_U32_NIL, SCS_VALUE_TYPE_fvector, store_x,
     &g.input.lateral_accel, false},
    {SCS_TELEMETRY_TRUCK_CHANNEL_wheel_susp_deflection, 0, SCS_VALUE_TYPE_float, store_float, &g.input.deflection[0],
     false},
    {SCS_TELEMETRY_TRUCK_CHANNEL_wheel_susp_deflection, 1, SCS_VALUE_TYPE_float, store_float, &g.input.deflection[1],
     false},
    {SCS_TELEMETRY_TRUCK_CHANNEL_wheel_on_ground, 0, SCS_VALUE_TYPE_bool, store_bool, &g.input.on_ground[0], false},
    {SCS_TELEMETRY_TRUCK_CHANNEL_wheel_on_ground, 1, SCS_VALUE_TYPE_bool, store_bool, &g.input.on_ground[1], false},
};

} // namespace

SCSAPI_RESULT scs_telemetry_init(const scs_u32_t version, const scs_telemetry_init_params_t *const params)
{
    if (version != SCS_TELEMETRY_VERSION_1_00 && version != SCS_TELEMETRY_VERSION_1_01)
        return SCS_RESULT_unsupported;
    const scs_telemetry_init_params_v100_t *const p = static_cast<const scs_telemetry_init_params_v100_t *>(params);

    g = Plugin();
    g.log = p->common.log;
    g.settings = ffb_settings_default();
    if (!ffb_settings_path(g.settings_path, sizeof g.settings_path))
        g.settings_path[0] = '\0';

    if (std::strcmp(p->common.game_id, SCS_GAME_ID_EUT2) != 0 && std::strcmp(p->common.game_id, SCS_GAME_ID_ATS) != 0)
        log_line(SCS_LOG_TYPE_warning, "unknown game '%s', values may be wrong", p->common.game_id);

    if (p->register_for_event(SCS_TELEMETRY_EVENT_frame_start, on_frame_start, NULL) != SCS_RESULT_ok ||
        p->register_for_event(SCS_TELEMETRY_EVENT_frame_end, on_frame_end, NULL) != SCS_RESULT_ok ||
        p->register_for_event(SCS_TELEMETRY_EVENT_paused, on_pause_change, NULL) != SCS_RESULT_ok ||
        p->register_for_event(SCS_TELEMETRY_EVENT_started, on_pause_change, NULL) != SCS_RESULT_ok) {
        log_line(SCS_LOG_TYPE_error, "could not register for telemetry events");
        return SCS_RESULT_generic_error;
    }
    for (const Channel &c : channels) {
        if (p->register_for_channel(c.name, c.index, c.type, SCS_TELEMETRY_CHANNEL_FLAG_none, c.store, c.target) ==
            SCS_RESULT_ok)
            continue;
        log_line(c.required ? SCS_LOG_TYPE_error : SCS_LOG_TYPE_warning, "channel %s is not available", c.name);
        if (c.required)
            return SCS_RESULT_generic_error;
    }
    check_settings();
    if (!wheel_output_start()) {
        log_line(SCS_LOG_TYPE_error, "could not start the wheel output");
        return SCS_RESULT_generic_error;
    }
    log_line(SCS_LOG_TYPE_message, "loaded, telemetry %u.%u", SCS_GET_MAJOR_VERSION(version),
             SCS_GET_MINOR_VERSION(version));
    return SCS_RESULT_ok;
}

SCSAPI_VOID scs_telemetry_shutdown(void)
{
    stop_output();
    wheel_output_stop();
    g.driving = false;
    log_line(SCS_LOG_TYPE_message, "stopped, forces are zero");
    g.log = NULL;
}
