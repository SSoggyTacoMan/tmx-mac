#ifndef CHECK_H
#define CHECK_H

#include <math.h>
#include <stdio.h>
#include <string.h>

static int checks, failures;

#define CHECK(cond)                                                      \
    do {                                                                 \
        checks++;                                                        \
        if (!(cond)) {                                                   \
            failures++;                                                  \
            fprintf(stderr, "%s:%d: failed: %s\n", __FILE__, __LINE__, #cond); \
        }                                                                \
    } while (0)

#define CHECK_NEAR(a, b, eps) CHECK(fabs((double)(a) - (double)(b)) <= (eps))
#define CHECK_CONTAINS(text, part)                                       \
    do {                                                                 \
        CHECK(strstr(text, part) != NULL);                               \
        if (!strstr(text, part))                                         \
            fprintf(stderr, "  wanted \"%s\" in:\n%s\n", part, text);    \
    } while (0)

static inline int check_report(const char *name)
{
    printf("%-12s %d checks, %d failed\n", name, checks, failures);
    return failures != 0;
}

#endif
