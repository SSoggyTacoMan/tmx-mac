#ifndef WHEEL_LOCK_H
#define WHEEL_LOCK_H

#include <stdbool.h>

/*
 * Only one program may send forces at a time: closing the wheel's session in
 * one of them ends it for all. The background service for Windows games lets
 * go of the wheel for as long as somebody holds this lock. A crash frees it.
 */

/* False if another program on this Mac has it. May wait a second for the service. */
bool wheel_lock_take(void);
void wheel_lock_release(void);

#endif
