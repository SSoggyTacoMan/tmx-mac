#include "hex.h"

#include <ctype.h>

static int digit(char c)
{
    if (c >= '0' && c <= '9')
        return c - '0';
    c = (char)tolower((unsigned char)c);
    return c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1;
}

bool hex_parse(const char *s, uint8_t *buf, size_t cap, size_t *len)
{
    size_t n = 0;

    for (;;) {
        while (isspace((unsigned char)*s))
            s++;
        if (!*s)
            break;
        int hi = digit(s[0]), lo = hi < 0 ? -1 : digit(s[1]);

        if (lo < 0 || n == cap)
            return false;
        buf[n++] = (uint8_t)(hi << 4 | lo);
        s += 2;
    }
    *len = n;
    return n > 0;
}
