/*
 * Loads the plugin the way ETS2 does (dlopen, then dlsym) and plays a short
 * drive to it. Must be x86_64, like the game. Uses the build with a fake wheel
 * (tests/fake_hid.c), and refuses to run with any other.
 */
#include <dlfcn.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

#include <map>
#include <string>
#include <vector>

#include "eurotrucks2/scssdk_eut2.h"
#include "eurotrucks2/scssdk_telemetry_eut2.h"
#include "scssdk_input.h"
#include "scssdk_telemetry.h"

#include "check.h"

namespace {

typedef scs_result_t (*init_fn)(scs_u32_t, const scs_telemetry_init_params_t *);
typedef void (*shutdown_fn)();
typedef int (*fake_fn)(const char *, int);

struct Channel {
    scs_value_type_t type;
    scs_telemetry_channel_callback_t callback;
    scs_context_t context;
};

std::vector<std::string> game_log;
std::map<scs_event_t, scs_telemetry_event_callback_t> events;
std::map<std::string, Channel> channels;
std::string missing_channel;

void log_message(const scs_log_type_t type, const scs_string_t text)
{
    game_log.push_back(std::to_string(type) + " " + text);
}

scs_result_t add_event(const scs_event_t e, const scs_telemetry_event_callback_t cb, const scs_context_t)
{
    return events.emplace(e, cb).second ? SCS_RESULT_ok : SCS_RESULT_already_registered;
}

scs_result_t remove_event(const scs_event_t) { return SCS_RESULT_ok; }

std::string key(const char *name, scs_u32_t index)
{
    return index == SCS_U32_NIL ? name : std::string(name) + "#" + std::to_string(index);
}

scs_result_t add_channel(const scs_string_t name, const scs_u32_t index, const scs_value_type_t type, const scs_u32_t,
                         const scs_telemetry_channel_callback_t cb, const scs_context_t context)
{
    if (missing_channel == name)
        return SCS_RESULT_not_found;
    return channels.emplace(key(name, index), Channel{type, cb, context}).second ? SCS_RESULT_ok
                                                                                 : SCS_RESULT_already_registered;
}

scs_result_t remove_channel(const scs_string_t, const scs_u32_t, const scs_value_type_t) { return SCS_RESULT_ok; }

scs_telemetry_init_params_v100_t params()
{
    scs_telemetry_init_params_v100_t p = {};

    p.common.game_name = "Test";
    p.common.game_id = SCS_GAME_ID_EUT2;
    p.common.game_version = SCS_TELEMETRY_EUT2_GAME_VERSION_CURRENT;
    p.common.log = log_message;
    p.register_for_event = add_event;
    p.unregister_from_event = remove_event;
    p.register_for_channel = add_channel;
    p.unregister_from_channel = remove_channel;
    return p;
}

void forget()
{
    game_log.clear();
    events.clear();
    channels.clear();
}

bool logged(const char *text)
{
    for (const std::string &l : game_log)
        if (l.find(text) != std::string::npos)
            return true;
    return false;
}

void send(const char *name, scs_u32_t index, float a)
{
    const Channel &c = channels.at(key(name, index));
    scs_value_t v = {};

    v.type = c.type;
    if (c.type == SCS_VALUE_TYPE_float)
        v.value_float.value = a;
    else if (c.type == SCS_VALUE_TYPE_bool)
        v.value_bool.value = a != 0;
    else
        v.value_fvector.x = a;
    c.callback(name, index, &v, c.context);
}

void frame(scs_timestamp_t us)
{
    scs_telemetry_frame_start_t f = {};

    f.paused_simulation_time = f.simulation_time = f.render_time = us;
    events.at(SCS_TELEMETRY_EVENT_frame_start)(SCS_TELEMETRY_EVENT_frame_start, &f, nullptr);
    if (us == 0) {
        send(SCS_TELEMETRY_TRUCK_CHANNEL_speed, SCS_U32_NIL, 20);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_effective_steering, SCS_U32_NIL, 0.2f);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_local_linear_acceleration, SCS_U32_NIL, -2);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_wheel_on_ground, 0, 1);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_wheel_on_ground, 1, 1);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_wheel_susp_deflection, 0, 0.02f);
        send(SCS_TELEMETRY_TRUCK_CHANNEL_wheel_susp_deflection, 1, 0.02f);
    }
    events.at(SCS_TELEMETRY_EVENT_frame_end)(SCS_TELEMETRY_EVENT_frame_end, nullptr, nullptr);
}

/* ---- input half ---- */

typedef scs_result_t (*input_init_fn)(scs_u32_t, const scs_input_init_params_t *);

std::vector<std::string> input_names;
std::vector<scs_value_type_t> input_types;
std::map<std::string, float> state;
scs_input_event_callback_t next_event;
bool refuse_device;

scs_result_t add_device(const scs_input_device_t *const d)
{
    if (refuse_device)
        return SCS_RESULT_generic_error;
    CHECK(d->type == SCS_INPUT_DEVICE_TYPE_semantical);
    input_names.clear();
    input_types.clear();
    for (scs_u32_t i = 0; i < d->input_count; i++) {
        for (const std::string &n : input_names)
            CHECK(n != d->inputs[i].name);
        CHECK(d->inputs[i].display_name != nullptr);
        input_names.push_back(d->inputs[i].name);
        input_types.push_back(d->inputs[i].value_type);
    }
    next_event = d->input_event_callback;
    return SCS_RESULT_ok;
}

/* What the game does once per frame. Returns the number of events. */
int poll_input(scs_u32_t flags = 0)
{
    scs_input_event_t e;
    int n = 0;

    for (flags |= SCS_INPUT_EVENT_CALLBACK_FLAG_first_in_frame; next_event(&e, flags, nullptr) == SCS_RESULT_ok; flags = 0) {
        CHECK(e.input_index < input_names.size() && n < 100);
        if (e.input_index >= input_names.size() || ++n > 100)
            break;
        state[input_names[e.input_index]] = input_types[e.input_index] == SCS_VALUE_TYPE_float
                                                ? e.value_float.value
                                                : static_cast<float>(e.value_bool.value);
    }
    return n;
}

void test_input(void *lib, fake_fn fake, const std::string &path, const scs_telemetry_init_params_v100_t &telemetry)
{
    const input_init_fn init = reinterpret_cast<input_init_fn>(dlsym(lib, "scs_input_init"));
    const shutdown_fn shutdown = reinterpret_cast<shutdown_fn>(dlsym(lib, "scs_input_shutdown"));
    scs_input_init_params_v100_t p = {};

    CHECK(init && shutdown);
    if (!init || !shutdown)
        return;
    p.common = telemetry.common;
    p.register_device = add_device;
    CHECK(init(SCS_MAKE_VERSION(2, 0), &p) == SCS_RESULT_unsupported);
    forget();
    fake("control", 0);
    CHECK(init(SCS_INPUT_VERSION_1_00, &p) == SCS_RESULT_ok);
    CHECK(logged("input ready: steering, gas, brake and 10 actions"));
    usleep(100000);
    CHECK(poll_input(SCS_INPUT_EVENT_CALLBACK_FLAG_first_after_activation) == static_cast<int>(input_names.size()));
    CHECK_NEAR(state.at("steering"), 0, 0.01);
    CHECK(state.at("aforward") == 0 && state.at("abackward") == 0 && state.at("gearup") == 0);
    CHECK(poll_input() == 0); /* nothing changed, nothing sent */

    fake("control", 1);
    usleep(60000);
    CHECK(poll_input() == 4);
    CHECK_NEAR(state.at("steering"), 1, 1e-6); /* right is positive, like a joystick's X */
    CHECK_NEAR(state.at("aforward"), 1, 1e-6);
    CHECK(state.at("abackward") == 0 && state.at("gearup") == 1 && state.at("rblinker") == 1);
    fake("control", 2);
    usleep(60000);
    poll_input();
    CHECK_NEAR(state.at("steering"), -1, 1e-6);
    CHECK_NEAR(state.at("abackward"), 1, 1e-6);
    CHECK(state.at("aforward") == 0 && state.at("activate") == 1 && state.at("gearup") == 0);
    fake("present", 0); /* unplugged with the brake pressed */
    for (int i = 0; i < 200; i++) {
        usleep(10000);
        poll_input();
        bool released = true;
        for (const auto &s : state)
            released = released && s.second == 0;
        if (released)
            break;
    }
    for (const auto &s : state)
        CHECK(s.second == 0);
    fake("present", 1);

    /* both halves share one wheel, and either may end first */
    const init_fn telemetry_init = reinterpret_cast<init_fn>(dlsym(lib, "scs_telemetry_init"));
    const shutdown_fn telemetry_shutdown = reinterpret_cast<shutdown_fn>(dlsym(lib, "scs_telemetry_shutdown"));

    events.clear();
    channels.clear();
    CHECK(telemetry_init(SCS_TELEMETRY_VERSION_1_01, &telemetry) == SCS_RESULT_ok);
    usleep(2300000); /* found again after the replug */
    CHECK(fake("session", -1) == 1 && fake("opens", -1) == fake("closes", -1) + 1);
    events.at(SCS_TELEMETRY_EVENT_started)(SCS_TELEMETRY_EVENT_started, nullptr, nullptr);
    for (int i = 0; i < 10; i++)
        frame(static_cast<scs_timestamp_t>(i) * 16667);
    usleep(50000);
    CHECK(fake("spring", -1) > 20);
    telemetry_shutdown();
    usleep(50000);
    CHECK(fake("session", -1) == 1 && fake("spring", -1) == 0 && fake("level", -1) == 0);
    poll_input();
    CHECK_NEAR(state.at("abackward"), 1, 1e-6);
    shutdown();
    CHECK(fake("session", -1) == 0 && fake("opens", -1) == fake("closes", -1));

    /* a wheel at 0.2 steers 0.2, or 0.104 with a softness of 0.5 */
    fake("control", 3);
    CHECK(init(SCS_INPUT_VERSION_1_00, &p) == SCS_RESULT_ok);
    usleep(60000);
    poll_input(SCS_INPUT_EVENT_CALLBACK_FLAG_first_after_activation);
    CHECK_NEAR(state.at("steering"), 0.2, 0.001);
    shutdown();
    FILE *soft = fopen(path.c_str(), "w");

    CHECK(soft != nullptr);
    fputs("steering_softness = 0.5\nbrake_softness = 1\n", soft);
    fclose(soft);
    CHECK(init(SCS_INPUT_VERSION_1_00, &p) == SCS_RESULT_ok);
    usleep(60000);
    poll_input(SCS_INPUT_EVENT_CALLBACK_FLAG_first_after_activation);
    CHECK_NEAR(state.at("steering"), 0.104, 0.001);
    fake("control", 4);
    usleep(60000);
    poll_input();
    CHECK_NEAR(state.at("aforward"), 0.5, 0.01);
    CHECK_NEAR(state.at("abackward"), 0.125, 0.01);
    shutdown();

    /* calibrated: 9 degrees to the right is straight, and the gas pedal only gets half way */
    soft = fopen(path.c_str(), "w");
    CHECK(soft != nullptr);
    fputs("wheel_centre = 9\ngas_released = 1000\ngas_pressed = 512\n", soft);
    fclose(soft);
    CHECK(init(SCS_INPUT_VERSION_1_00, &p) == SCS_RESULT_ok);
    usleep(60000);
    poll_input(SCS_INPUT_EVENT_CALLBACK_FLAG_first_after_activation);
    CHECK_NEAR(state.at("steering"), -9.0 / 459, 0.001);
    CHECK_NEAR(state.at("aforward"), 1, 0.001);
    shutdown();

    /* own button settings: shared action, no action, an axis is not allowed */
    FILE *f = fopen(path.c_str(), "w");

    CHECK(f != nullptr);
    fputs("button1 = horn\nbutton2 = horn\nbutton5 = none\nbutton3 = steering\n", f);
    fclose(f);
    CHECK(init(SCS_INPUT_VERSION_1_00, &p) == SCS_RESULT_ok);
    CHECK(input_names.size() == 3 + 7);
    fake("control", 1);
    usleep(60000);
    state.clear();
    poll_input(SCS_INPUT_EVENT_CALLBACK_FLAG_first_after_activation);
    CHECK(state.at("horn") == 1 && !state.count("activate") && !state.count("light"));
    CHECK_NEAR(state.at("steering"), 1, 1e-6);
    shutdown();

    refuse_device = true;
    CHECK(init(SCS_INPUT_VERSION_1_00, &p) == SCS_RESULT_generic_error);
    CHECK(fake("opens", -1) == fake("closes", -1) && fake("bad", -1) == 0);
    fake("control", 0);
}

} // namespace

int main(int argc, char **argv)
{
    CHECK(argc == 2);
    void *lib = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);

    if (!lib) {
        fprintf(stderr, "%s\n", dlerror());
        return 1;
    }
    init_fn init = reinterpret_cast<init_fn>(dlsym(lib, "scs_telemetry_init"));
    shutdown_fn shutdown = reinterpret_cast<shutdown_fn>(dlsym(lib, "scs_telemetry_shutdown"));

    CHECK(init && shutdown);
    if (!init || !shutdown)
        return 1;
    fake_fn fake = reinterpret_cast<fake_fn>(dlsym(lib, "fake_get"));

    if (!fake) {
        fprintf(stderr, "this build could reach a real wheel, not running it\n");
        return 1;
    }
    char settings[] = "/tmp/tmxffb_test_XXXXXX";

    CHECK(mkdtemp(settings) != nullptr);
    const std::string path = std::string(settings) + "/new/settings.ini";

    setenv("TMXFFB_SETTINGS", path.c_str(), 1);
    setenv("HOME", settings, 1); /* for the lock */
    mkdir((std::string(settings) + "/Library").c_str(), 0755);
    mkdir((std::string(settings) + "/Library/Application Support").c_str(), 0755);
    const scs_telemetry_init_params_v100_t p = params();

    CHECK(init(SCS_MAKE_VERSION(2, 0), &p) == SCS_RESULT_unsupported);
    CHECK(events.empty());

    /* twice, because the game's "sdk reinit" command does exactly this */
    for (int round = 0; round < 2; round++) {
        forget();
        CHECK(init(SCS_TELEMETRY_VERSION_1_01, &p) == SCS_RESULT_ok);
        CHECK(events.size() == 4 && channels.size() == 8);
        CHECK(logged("loaded, telemetry 1.1"));
        CHECK(access(path.c_str(), R_OK) == 0); /* created with the defaults */
        usleep(100000);
        CHECK(fake("session", -1) == 1 && fake("spring", -1) == 0 && fake("level", -1) == 0);

        frame(0); /* not driving yet: no force line */
        CHECK(!logged("speed="));
        events.at(SCS_TELEMETRY_EVENT_started)(SCS_TELEMETRY_EVENT_started, nullptr, nullptr);
        frame(0);
        CHECK(logged("speed=72.0 km/h"));
        for (int i = 1; i < 60; i++) {
            frame(static_cast<scs_timestamp_t>(i) * 16667);
            usleep(2000);
        }
        CHECK(fake("spring", -1) > 20);
        CHECK(fake("level", -1) < 0); /* left turn, push to the right, which is negative on this wheel */
        usleep(400000);               /* the game hangs */
        CHECK(fake("spring", -1) == 0 && fake("level", -1) == 0);
        /* the game goes on; a busy Mac may take more than one frame to get there */
        for (int i = 61; i < 200 && fake("spring", -1) <= 20; i++) {
            frame(static_cast<scs_timestamp_t>(i) * 16667);
            usleep(10000);
        }
        CHECK(fake("spring", -1) > 20);
        events.at(SCS_TELEMETRY_EVENT_paused)(SCS_TELEMETRY_EVENT_paused, nullptr, nullptr);
        usleep(50000);
        CHECK(fake("spring", -1) == 0 && fake("level", -1) == 0 && fake("session", -1) == 1);
        CHECK(logged("paused, forces are zero"));
        shutdown();
        CHECK(logged("stopped, forces are zero"));
        CHECK(fake("session", -1) == 0 && fake("opens", -1) == fake("closes", -1) && fake("bad", -1) == 0);
        for (const std::string &l : game_log)
            CHECK(l.compare(0, 2, "0 ") == 0); /* no warnings, no errors */
    }

    /* settings are read again while the game runs, and the wheel may come and go */
    forget();
    fake("present", 0);
    CHECK(init(SCS_TELEMETRY_VERSION_1_00, &p) == SCS_RESULT_ok);
    events.at(SCS_TELEMETRY_EVENT_started)(SCS_TELEMETRY_EVENT_started, nullptr, nullptr);
    frame(0);
    fake("present", 1);
    FILE *f = fopen(path.c_str(), "w");

    CHECK(f != nullptr);
    fputs("strength = 0\nnonsense\nrotation = 270\n", f);
    fclose(f);
    for (int i = 1; i < 260; i++) {
        frame(static_cast<scs_timestamp_t>(i) * 16667);
        usleep(10000);
    }
    CHECK(logged("wheel connected"));
    CHECK(logged("line 2 is not understood"));
    CHECK(logged("settings loaded, strength 0.00"));
    CHECK(fake("rotation", -1) == 0x3fff);
    CHECK(fake("session", -1) == 1 && fake("spring", -1) == 0 && fake("level", -1) == 0);
    fake("present", 0);
    for (int i = 260; i < 380; i++) {
        frame(static_cast<scs_timestamp_t>(i) * 16667);
        usleep(10000);
    }
    CHECK(logged("wheel not connected"));
    fake("present", 1);
    shutdown();
    unlink(path.c_str());

    test_input(lib, fake, path, p);

    forget();
    missing_channel = SCS_TELEMETRY_TRUCK_CHANNEL_wheel_on_ground;
    CHECK(init(SCS_TELEMETRY_VERSION_1_01, &p) == SCS_RESULT_ok);
    CHECK(logged("1 [tmxffb] channel truck.wheel.on_ground is not available"));
    shutdown();

    forget();
    missing_channel = SCS_TELEMETRY_TRUCK_CHANNEL_speed;
    CHECK(init(SCS_TELEMETRY_VERSION_1_01, &p) == SCS_RESULT_generic_error);
    unlink(path.c_str());
    rmdir((std::string(settings) + "/new").c_str());
    system((std::string("rm -rf '") + settings + "'").c_str());

    dlclose(lib);
    return check_report("plugin");
}
