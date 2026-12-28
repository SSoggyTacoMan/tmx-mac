#ifndef TMX_HEX_H
#define TMX_HEX_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/*
 * Parses hex byte pairs, with optional whitespace between bytes. Returns false
 * on any other character, on half a byte, on empty input or if it does not fit.
 */
bool hex_parse(const char *s, uint8_t *buf, size_t cap, size_t *len);

#endif
