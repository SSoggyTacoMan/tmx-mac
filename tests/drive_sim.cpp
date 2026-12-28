/*
 * drive_sim - loads the REAL plugin and plays a 20 second drive to it.
 * MOVES THE WHEEL if one is connected. Not part of "make test".
 */
#include <dlfcn.h>
#include <math.h>
#include <stdio.h>
#include <unistd.h>

#include <map>
#include <string>

#include "eurotrucks2/scssdk_eut2.h"
#include "eurotrucks2/scssdk_telemetry_eut2.h"
#include "scssdk_input.h"
#include "scssdk_telemetry.h"

namespace {

struct Channel {
    scs_value_type_t type;
    scs_telemetry_channel_callback_t callback;
    scs_context_t context;
};
std::map<scs_event_t, scs_telemetry_event_callback_t> events;
std::map<std::string, Channel> channels;

std::string key(const char *n, scs_u32_t i) { return i == SCS_U32_NIL ? n : std::string(n) + "#" + std::to_string(i); }
void log_message(const scs_log_type_t, const scs_string_t text) { printf("%s\n", text); }
scs_result_t add_event(const scs_event_t e, const scs_telemetry_event_callback_t cb, const scs_context_t)
{
    events[e] = cb;
    return SCS_RESULT_ok;
}
scs_result_t add_channel(const scs_string_t n, const scs_u32_t i, const scs_value_type_t t, const scs_u32_t,
                         const scs_telemetry_channel_callback_t cb, const scs_context_t c)
{
    channels[key(n, i)] = Channel{t, cb, c};
    return SCS_RESULT_ok;
}
void send(const char *n, scs_u32_t i, float a)
{
    const Channel &c = channels.at(key(n, i));
    scs_value_t v = {};

    v.type = c.type;
    if (c.type == SCS_VALUE_TYPE_float)
        v.value_float.value = a;
    else if (c.type == SCS_VALUE_TYPE_bool)
        v.value_bool.value = a != 0;
    else
        v.value_fvector.x = a;
    c.callback(n, i, &v, c.context);
}

scs_input_event_callback_t next_event;
float axes[3];
scs_result_t add_device(const scs_input_device_t *const d)
{
    next_event = d->input_event_callback;
    return SCS_RESULT_ok;
}
void poll_input()
{
    scs_input_event_t e;

    for (scs_u32_t flags = SCS_INPUT_EVENT_CALLBACK_FLAG_first_in_frame; next_event(&e, flags, nullptr) == SCS_RESULT_ok;
         flags = 0)
        if (e.input_index < 3)
            axes[e.input_index] = e.value_float.value;
}

} // namespace

int main(int argc, char **argv)
{
    void *lib = argc == 2 ? dlopen(argv[1], RTLD_NOW) : nullptr;

    if (!lib)
        return fprintf(stderr, "usage: drive_sim PLUGIN\n"), 2;
    auto init = reinterpret_cast<scs_result_t (*)(scs_u32_t, const scs_telemetry_init_params_t *)>(
        dlsym(lib, "scs_telemetry_init"));
    auto shutdown = reinterpret_cast<void (*)()>(dlsym(lib, "scs_telemetry_shutdown"));
    scs_telemetry_init_params_v100_t p = {};

    setvbuf(stdout, nullptr, _IOLBF, 0);
    p.common.game_name = p.common.game_id = SCS_GAME_ID_EUT2;
    p.common.log = log_message;
    p.register_for_event = add_event;
    p.register_for_channel = add_channel;
    if (init(SCS_TELEMETRY_VERSION_1_01, &p) != SCS_RESULT_ok)
        return 1;
    auto input_init = reinterpret_cast<scs_result_t (*)(scs_u32_t, const scs_input_init_params_t *)>(
        dlsym(lib, "scs_input_init"));
    scs_input_init_params_v100_t ip = {};

    ip.common = p.common;
    ip.register_device = add_device;
    if (input_init(SCS_INPUT_VERSION_1_00, &ip) != SCS_RESULT_ok)
        return 1;
    usleep(500000);
    events[SCS_TELEMETRY_EVENT_started](SCS_TELEMETRY_EVENT_started, nullptr, nullptr);
    for (int i = 0; i < 20 * 60; i++) {
        const float t = static_cast<float>(i) / 60;
        const float speed = fminf(t * 4, 20);
        /* 6-10 s left turn, 11-15 s right turn, 16-18 s bumps on the left */
        const float steer = t > 6 && t < 10 ? 0.15f : t > 11 && t < 15 ? -0.15f : 0;
        const float bump = t > 16 && t < 18 && i % 30 < 3 ? 0.02f : 0;
        scs_telemetry_frame_start_t f = {};

        f.paused_simulation_time = static_cast<scs_timestamp_t>(i) * 16667;
        events[SCS_TELEMETRY_EVENT_frame_start](SCS_TELEMETRY_EVENT_frame_start, &f, nullptr);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_speed, SCS_U32_NIL, speed);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_effective_steering, SCS_U32_NIL, steer);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_local_linear_acceleration, SCS_U32_NIL, -steer * 40);
        for (scs_u32_t w = 0; w < 2; w++) {
            send(SCS_TELEMETRY_TRUCK_CHANNEL_wheel_on_ground, w, 1);
            send(SCS_TELEMETRY_TRUCK_CHANNEL_wheel_susp_deflection, w, w ? 0 : bump);
        }
        events[SCS_TELEMETRY_EVENT_frame_end](SCS_TELEMETRY_EVENT_frame_end, nullptr, nullptr);
        poll_input();
        if (i % 60 == 0)
            printf("%4.1f s: wheel %+.4f gas %.2f brake %.2f\n", static_cast<double>(t), axes[0], axes[1], axes[2]);
        usleep(16667);
    }
    shutdown();
    reinterpret_cast<void (*)()>(dlsym(lib, "scs_input_shutdown"))();
    return 0;
}
