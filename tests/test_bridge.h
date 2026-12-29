/* What the app's tests see: the app's own C code, plus the handle on the fake wheel. */
#include "../app/bridge.h"

/* Reads a value of the fake wheel, or sets it when set is not negative. See fake_hid.c. */
int fake_get(const char *what, int set);
