/**
 * @file text.c
 * @brief Measures, breaks and outlines text with the bundled fonts, without help from the system.
 */
#include "draw.h"
#include "stb.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

struct font {
    stbtt_fontinfo info;
    uint8_t *data;
    const font *next;      /**< Stands in for missing characters. */
    float ascent, descent; /**< In font units. */
};

/** A character as one font draws it. */
typedef struct {
    const font *face;
    int index;
} glyph;

/** The sign for text that was cut off. */
static const char DOTS[] = "\xE2\x80\xA6";

font *book_font_open(const uint8_t *data, size_t size) {
    font *f = calloc(1U, sizeof *f);
    if (f == NULL) {
        return NULL;
    }
    f->data = malloc(size);
    if (f->data == NULL) {
        free(f);
        return NULL;
    }
    memcpy(f->data, data, size);
    if (stbtt_InitFont(&f->info, f->data, 0) == 0) {
        book_font_close(f);
        return NULL;
    }
    int a = 0;
    int d = 0;
    stbtt_GetFontVMetrics(&f->info, &a, &d, NULL);
    f->ascent = (float)a;
    f->descent = (float)-d;
    return f;
}

void book_font_close(font *f) {
    if (f != NULL) {
        free(f->data);
        free(f);
    }
}

void book_font_link(font *f, const font *next) { f->next = next; }

int book_next_char(const char *text, size_t length, size_t *at) {
    const uint8_t *s = (const uint8_t *)text;
    const uint8_t b = s[*at];
    (*at)++;
    const int more = b >= 0xF0U ? 3 : b >= 0xE0U ? 2 : b >= 0xC0U ? 1 : 0;
    if (more == 0) {
        return b < 0x80U ? (int)b : 0xFFFD;
    }
    int c = (int)b & (0x3F >> more);
    for (int i = 0; i < more; i++) {
        if (*at >= length || (s[*at] & 0xC0U) != 0x80U) {
            return 0xFFFD;
        }
        c = c * 64 + (int)(s[*at] & 0x3FU);
        (*at)++;
    }
    return c;
}

/** The first font of the chain that has a character; index 0 when none has it. */
static glyph find(const font *f, int c) {
    for (const font *g = f; g != NULL; g = g->next) {
        const int index = stbtt_FindGlyphIndex(&g->info, c);
        if (index != 0) {
            return (glyph){g, index};
        }
    }
    return (glyph){f, 0};
}

/** Glyph of the character at a position, or an empty one at the end; moves the position on. */
static glyph glyph_at(const font *f, const char *text, size_t length, size_t *at) {
    return *at < length ? find(f, book_next_char(text, length, at)) : (glyph){NULL, 0};
}

/** Points per font unit. */
static float unit(const font *f, float size) { return stbtt_ScaleForMappingEmToPixels(&f->info, size); }

/** Distance from one glyph to the next one, which is empty at the end of a run. */
static float advance(const lettering *l, glyph g, glyph next) {
    int w = 0;
    stbtt_GetGlyphHMetrics(&g.face->info, g.index, &w, NULL);
    if (next.face == g.face) {
        w += stbtt_GetGlyphKernAdvance(&g.face->info, g.index, next.index);
    }
    return (float)w * unit(g.face, l->size) + l->spacing;
}

/** True for characters that separate words. */
static bool is_space(int c) { return (c >= 9 && c <= 13) || c == ' ' || (c >= 0x2000 && c <= 0x200A) || c == 0x3000; }

/** True for characters that only control others, although a font may show something for them. */
static bool is_control(int c) { return c < 0x20 || (c >= 0x7F && c < 0xA0) || c == 0xAD || (c >= 0x200B && c <= 0x200F); }

void book_text_clean(const font *f, const char *text, char *out, size_t room) {
    const size_t length = strlen(text);
    size_t n = 0U;
    bool gap = false;
    for (size_t at = 0U; at < length;) {
        const size_t from = at;
        const int c = book_next_char(text, length, &at);
        if (is_space(c)) {
            gap = n > 0U;
        } else if (!is_control(c) && find(f, c).index != 0) {
            if (n + (at - from) + 2U > room) {
                break;
            }
            if (gap) {
                out[n++] = ' ';
                gap = false;
            }
            memcpy(&out[n], &text[from], at - from);
            n += at - from;
        }
    }
    out[n] = '\0';
}

float book_text_width(const lettering *l, const char *text, size_t length) {
    float x = 0.0F;
    size_t at = 0U;
    for (glyph g = glyph_at(l->face, text, length, &at); g.face != NULL;) {
        const glyph next = glyph_at(l->face, text, length, &at);
        x += advance(l, g, next);
        g = next;
    }
    return x;
}

float book_text_capital(const lettering *l) {
    int top = 0;
    (void)stbtt_GetCodepointBox(&l->face->info, 'H', NULL, NULL, NULL, &top);
    return (float)top * unit(l->face, l->size);
}

/** Adds one glyph outline to the current path with its origin at x and y. */
static void outline(plutovg_canvas_t *c, glyph g, float k, float x, float y) {
    stbtt_vertex *v = NULL;
    const int n = stbtt_GetGlyphShape(&g.face->info, g.index, &v);
    for (int i = 0; i < n; i++) {
        const float px = x + (float)v[i].x * k;
        const float py = y - (float)v[i].y * k;
        if (v[i].type == STBTT_vmove) {
            if (i > 0) {
                plutovg_canvas_close_path(c);
            }
            plutovg_canvas_move_to(c, px, py);
        } else if (v[i].type == STBTT_vline) {
            plutovg_canvas_line_to(c, px, py);
        } else {
            plutovg_canvas_quad_to(c, x + (float)v[i].cx * k, y - (float)v[i].cy * k, px, py);
        }
    }
    if (n > 0) {
        plutovg_canvas_close_path(c);
    }
    stbtt_FreeShape(&g.face->info, v);
}

void book_text_path(target *t, const lettering *l, float line, const char *text, size_t length, float x, float y) {
    const float up = roundf(l->face->ascent * unit(l->face, l->size));
    const float down = roundf(l->face->descent * unit(l->face, l->size));
    const float base = y + (line - up - down) / 2.0F + up;
    size_t at = 0U;
    for (glyph g = glyph_at(l->face, text, length, &at); g.face != NULL;) {
        const glyph next = glyph_at(l->face, text, length, &at);
        outline(t->canvas, g, unit(g.face, l->size), x, base);
        x += advance(l, g, next);
        g = next;
    }
}

/** Longest beginning of the text, in bytes, that fits a width. */
static size_t fitting(const lettering *l, const char *text, float width) {
    const size_t length = strlen(text);
    size_t fits = 0U;
    float x = 0.0F;
    for (size_t at = 0U; at < length; fits = at) {
        const size_t from = at;
        (void)book_next_char(text, length, &at);
        x += book_text_width(l, &text[from], at - from);
        if (x > width) {
            break;
        }
    }
    return fits;
}

float book_text_line_width(const lettering *l, const char *text, float room) {
    const float w = book_text_width(l, text, strlen(text));
    if (w <= room) {
        return w;
    }
    const float tail = book_text_width(l, DOTS, 3U);
    return book_text_width(l, text, fitting(l, text, room - tail)) + tail;
}

void book_text_line(target *t, const lettering *l, float line, const char *text, float room, float x, float y) {
    size_t n = strlen(text);
    if (book_text_width(l, text, n) > room) {
        n = fitting(l, text, room - book_text_width(l, DOTS, 3U));
        book_text_path(t, l, line, DOTS, 3U, x + book_text_width(l, text, n), y);
    }
    book_text_path(t, l, line, text, n, x, y);
}

/** True for East Asian characters, between which a line may break anywhere. */
static bool is_wide(int c) { return c >= 0x2E80 && c <= 0xFFEF; }

/** True for East Asian characters that never start a line. */
static bool is_closing(int c) {
    static const int closing[] = {0x3001, 0x3002, 0x300D, 0x300F, 0x3011, 0x30FC, 0xFF01, 0xFF09, 0xFF0C, 0xFF1A, 0xFF1F};
    for (int i = 0; i < COUNT(closing); i++) {
        if (closing[i] == c) {
            return true;
        }
    }
    return false;
}

/** True for what stands between two words and is not printed itself. */
static bool is_break(char c) { return c == ' ' || c == '\n'; }

/** End of the word starting at a position; a hyphen ends its word. */
static size_t word_end(const char *text, size_t length, size_t from) {
    size_t at = from;
    bool wide = false;
    while (at < length) {
        size_t next = at;
        const int c = book_next_char(text, length, &next);
        if (c == ' ' || c == '\n' || (at > from && (wide || is_wide(c)) && !is_closing(c))) {
            return at;
        }
        if (c == '-') {
            return next;
        }
        wide = is_wide(c);
        at = next;
    }
    return at;
}

float book_widest_word(const lettering *l, const char *text) {
    const size_t length = strlen(text);
    float widest = 0.0F;
    for (size_t at = 0U; at < length;) {
        const size_t end = word_end(text, length, at);
        widest = fmaxf(widest, book_text_width(l, &text[at], end - at));
        at = is_break(text[end]) ? end + 1U : end;
    }
    return widest;
}

int book_text_block(target *t, const lettering *l, float line, const char *text, book_rect r, bool centered, int max_lines) {
    const size_t length = strlen(text);
    int lines = 0;
    for (size_t at = 0U; at < length && lines < max_lines; lines++) {
        size_t end = word_end(text, length, at);
        float w = book_text_width(l, &text[at], end - at);
        if (w > r.w) {
            // A word wider than the line breaks wherever it has to, after one character at least
            const size_t fits = fitting(l, &text[at], r.w);
            size_t one = at;
            (void)book_next_char(text, length, &one);
            end = fits > 0U ? at + fits : one;
        }
        while (end < length && w <= r.w && text[end] != '\n') {
            const size_t next = word_end(text, length, text[end] == ' ' ? end + 1U : end);
            w += book_text_width(l, &text[end], next - end);
            end = w <= r.w ? next : end;
        }
        if (t != NULL) {
            const float y = r.y + (float)lines * line;
            const bool cut = lines + 1 == max_lines && end < length && text[end] != '\n';
            w = cut ? book_text_line_width(l, &text[at], r.w) : book_text_width(l, &text[at], end - at);
            const float x = centered ? r.x + (r.w - w) / 2.0F : r.x;
            if (cut) {
                book_text_line(t, l, line, &text[at], r.w, x, y);
            } else {
                book_text_path(t, l, line, &text[at], end - at, x, y);
            }
        }
        at = end < length && is_break(text[end]) ? end + 1U : end;
    }
    return lines;
}
