#ifndef TMX_SWITCH_H
#define TMX_SWITCH_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

/*
 * Mode-switch logic for the Thrustmaster TMX and T150, without any USB code: everything
 * that touches the system goes through struct tmx_io, so tests can run the
 * whole flow against a fake wheel. Protocol source: docs/research.md 1.2.
 */

enum {
    TMX_VENDOR = 0x044f,
    TMX_PID_GIP = 0xb67e,          /* power-on mode */
    TMX_PID_INTERMEDIATE = 0xb65d, /* shared with other Thrustmaster wheels */
    TMX_PID_NATIVE = 0xb67f,       /* HID joystick */
    T150_PID_NATIVE = 0xb677,      /* the T150's. It starts in B65D, and goes there in one step */
};

enum tmx_step { TMX_STEP_1, TMX_STEP_2, T150_STEP, TMX_STEP_COUNT };

struct tmx_request {
    uint16_t from_pid, to_pid;
    uint8_t setup[8];
};

/* The only three requests this project may send. No code path takes other bytes. */
extern const struct tmx_request tmx_requests[TMX_STEP_COUNT];

struct tmx_setup {
    uint8_t type, request;
    uint16_t value, index, length;
};

struct tmx_setup tmx_setup_fields(enum tmx_step step);

struct tmx_device {
    uint64_t entry_id; /* changes every time the wheel re-enumerates */
    uint32_t location; /* identifies the USB port, survives re-enumeration */
    uint16_t pid;
    char owner[96]; /* process holding the device exclusively, or "" */
};

enum tmx_send_result {
    TMX_SEND_OK,
    TMX_SEND_LEFT_BUS, /* errors that a wheel causes by disconnecting at once */
    TMX_SEND_FAILED,
};

struct tmx_io {
    void *ctx;
    /* Lists TMX-related devices. Returns the count, or -1 on error. */
    int (*list)(void *ctx, struct tmx_device *out, int cap);
    enum tmx_send_result (*send)(void *ctx, const struct tmx_device *dev, enum tmx_step step, char *detail,
                                 size_t detail_size);
    /*
     * Asks a wheel in B65D, where many Thrustmaster wheels look the same, whether it is a T150. Only reads.
     * False if it is not, or if it does not say.
     */
    bool (*is_t150)(void *ctx, const struct tmx_device *dev);
    bool (*steam_running)(void *ctx);
    void (*sleep_ms)(void *ctx, unsigned ms);
    bool (*interrupted)(void *ctx);
};

enum tmx_exit {
    TMX_EXIT_OK = 0,
    TMX_EXIT_REFUSED = 1, /* nothing was sent */
    TMX_EXIT_USAGE = 2,
    TMX_EXIT_FAILED = 3, /* something was sent and the result is not as expected */
    TMX_EXIT_INTERRUPTED = 130,
};

int tmx_switch_run(int argc, char *const *argv, const struct tmx_io *io, FILE *out);

#endif
