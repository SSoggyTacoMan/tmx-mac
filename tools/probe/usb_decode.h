#ifndef USB_DECODE_H
#define USB_DECODE_H

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

/*
 * Prints a USB configuration descriptor with everything nested in it. Returns
 * the number of problems found (bad lengths, counts that do not add up); each
 * one is also printed as a line starting with "PROBLEM".
 */
int usb_decode_configuration(FILE *out, const uint8_t *d, size_t len);

#endif
