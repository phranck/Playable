/**
 * @file permanent.c
 * @brief The permanent ID of a podcast that names none itself.
 */
#include "book.h"
#include <string.h>

/** State of a running SHA-1. The algorithm is prescribed by UUID version 5; nothing here is a secret. */
typedef struct {
    uint32_t h[5];
    uint8_t block[64];
    size_t used;
} sha1;

/** Rotates bits to the left. */
static uint32_t rotated(uint32_t v, uint32_t n) { return v << n | v >> (32U - n); }

/** Works off a full block. */
static void work(sha1 *s) {
    uint32_t w[80];
    for (size_t i = 0U; i < 16U; i++) {
        const uint8_t *b = &s->block[i * 4U];
        w[i] = (uint32_t)b[0] << 24U | (uint32_t)b[1] << 16U | (uint32_t)b[2] << 8U | (uint32_t)b[3];
    }
    for (size_t i = 16U; i < 80U; i++) {
        w[i] = rotated(w[i - 3U] ^ w[i - 8U] ^ w[i - 14U] ^ w[i - 16U], 1U);
    }
    uint32_t a = s->h[0];
    uint32_t b = s->h[1];
    uint32_t c = s->h[2];
    uint32_t d = s->h[3];
    uint32_t e = s->h[4];
    for (size_t i = 0U; i < 80U; i++) {
        const uint32_t f = i < 20U ? ((b & c) | (~b & d)) + 0x5A827999U
                           : i < 40U ? (b ^ c ^ d) + 0x6ED9EBA1U
                           : i < 60U ? ((b & c) | (b & d) | (c & d)) + 0x8F1BBCDCU
                                     : (b ^ c ^ d) + 0xCA62C1D6U;
        const uint32_t next = rotated(a, 5U) + f + e + w[i];
        e = d;
        d = c;
        c = rotated(b, 30U);
        b = a;
        a = next;
    }
    s->h[0] += a;
    s->h[1] += b;
    s->h[2] += c;
    s->h[3] += d;
    s->h[4] += e;
    s->used = 0U;
}

/** Adds one byte. */
static void add(sha1 *s, uint8_t byte) {
    s->block[s->used++] = byte;
    if (s->used == sizeof s->block) {
        work(s);
    }
}

/** Closes the message and works off the last block. */
static void finish(sha1 *s, uint64_t bytes) {
    add(s, 0x80U);
    while (s->used != 56U) {
        add(s, 0U);
    }
    for (uint32_t i = 0U; i < 8U; i++) {
        add(s, (uint8_t)(bytes * 8U >> (56U - i * 8U)));
    }
}

bool book_permanent_id(const char *address, char id[BOOK_ID_BYTES]) {
    // Namespace for podcasts: ead4c236-bf58-58c6-a2c6-a6b28d128cb6
    static const uint8_t space[16] = {0xEA, 0xD4, 0xC2, 0x36, 0xBF, 0x58, 0x58, 0xC6, 0xA2, 0xC6, 0xA6, 0xB2, 0x8D, 0x12, 0x8C, 0xB6};
    static const char hex[] = "0123456789abcdef";
    if (address == NULL || id == NULL) {
        return false;
    }
    const char *scheme = strstr(address, "://");
    const char *from = scheme != NULL && scheme == address + strcspn(address, ":/?#") ? scheme + 3 : address;
    size_t length = strlen(from);
    while (length > 0U && from[length - 1U] == '/') {
        length--;
    }
    if (length == 0U) {
        return false;
    }
    sha1 s = {.h = {0x67452301U, 0xEFCDAB89U, 0x98BADCFEU, 0x10325476U, 0xC3D2E1F0U}, .used = 0U};
    for (size_t i = 0U; i < sizeof space; i++) {
        add(&s, space[i]);
    }
    for (size_t i = 0U; i < length; i++) {
        add(&s, (uint8_t)from[i]);
    }
    finish(&s, (uint64_t)sizeof space + (uint64_t)length);
    char *out = id;
    for (uint32_t i = 0U; i < 16U; i++) {
        uint32_t byte = s.h[i / 4U] >> (24U - i % 4U * 8U) & 255U;
        byte = i == 6U ? (byte & 0x0FU) | 0x50U : i == 8U ? (byte & 0x3FU) | 0x80U : byte;
        if (i == 4U || i == 6U || i == 8U || i == 10U) {
            *out++ = '-';
        }
        *out++ = hex[byte >> 4U];
        *out++ = hex[byte & 15U];
    }
    *out = '\0';
    return true;
}
