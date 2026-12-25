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
    float ascent, descent; /**< In font units. */
};

font *font_open(const uint8_t *data, size_t size) {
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
        font_close(f);
        return NULL;
    }
    int a = 0;
    int d = 0;
    stbtt_GetFontVMetrics(&f->info, &a, &d, NULL);
    f->ascent = (float)a;
    f->descent = (float)-d;
    return f;
}

void font_close(font *f) {
    if (f != NULL) {
        free(f->data);
        free(f);
    }
}

/** Reads the next character of UTF-8 text; broken bytes count as one replacement character each. */
static int next_char(const char *text, size_t length, size_t *at) {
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

/** Distance from one glyph to the next; next is 0 at the end of a run. */
static float advance(const font *f, float unit, float spacing, int glyph, int next) {
    int w = 0;
    stbtt_GetGlyphHMetrics(&f->info, glyph, &w, NULL);
    if (next != 0) {
        w += stbtt_GetGlyphKernAdvance(&f->info, glyph, next);
    }
    return (float)w * unit + spacing;
}

/** Glyph of the character at a position, or 0 at the end; moves the position on. */
static int glyph_at(const font *f, const char *text, size_t length, size_t *at) {
    return *at < length ? stbtt_FindGlyphIndex(&f->info, next_char(text, length, at)) : 0;
}

float text_width(const font *f, float size, float spacing, const char *text, size_t length) {
    const float unit = stbtt_ScaleForMappingEmToPixels(&f->info, size);
    float x = 0.0F;
    size_t at = 0U;
    int g = glyph_at(f, text, length, &at);
    bool more = length > 0U;
    while (more) {
        more = at < length;
        const int n = glyph_at(f, text, length, &at);
        x += advance(f, unit, spacing, g, n);
        g = n;
    }
    return x;
}

float text_capital(const font *f, float size) {
    int top = 0;
    (void)stbtt_GetCodepointBox(&f->info, 'H', NULL, NULL, NULL, &top);
    return (float)top * stbtt_ScaleForMappingEmToPixels(&f->info, size);
}

/** Adds one glyph outline to the current path with its origin at x and y. */
static void outline(plutovg_canvas_t *c, const font *f, float unit, int glyph, float x, float y) {
    stbtt_vertex *v = NULL;
    const int n = stbtt_GetGlyphShape(&f->info, glyph, &v);
    for (int i = 0; i < n; i++) {
        const float px = x + (float)v[i].x * unit;
        const float py = y - (float)v[i].y * unit;
        if (v[i].type == STBTT_vmove) {
            if (i > 0) {
                plutovg_canvas_close_path(c);
            }
            plutovg_canvas_move_to(c, px, py);
        } else if (v[i].type == STBTT_vline) {
            plutovg_canvas_line_to(c, px, py);
        } else {
            plutovg_canvas_quad_to(c, x + (float)v[i].cx * unit, y - (float)v[i].cy * unit, px, py);
        }
    }
    if (n > 0) {
        plutovg_canvas_close_path(c);
    }
    stbtt_FreeShape(&f->info, v);
}

void text_path(target *t, const font *f, float size, float spacing, float line, const char *text, size_t length, float x,
               float y) {
    const float unit = stbtt_ScaleForMappingEmToPixels(&f->info, size);
    const float base = y + (line - roundf(f->ascent * unit) - roundf(f->descent * unit)) / 2.0F + roundf(f->ascent * unit);
    size_t at = 0U;
    int g = glyph_at(f, text, length, &at);
    bool more = length > 0U;
    while (more) {
        more = at < length;
        const int n = glyph_at(f, text, length, &at);
        outline(t->canvas, f, unit, g, x, base);
        x += advance(f, unit, spacing, g, n);
        g = n;
    }
}

size_t text_fit(const font *f, float size, float spacing, const char *text, float width) {
    const size_t length = strlen(text);
    size_t fits = 0U;
    size_t at = 0U;
    while (at < length) {
        (void)next_char(text, length, &at);
        if (text_width(f, size, spacing, text, at) > width) {
            break;
        }
        fits = at;
    }
    return fits;
}

/** End of the word starting at a position; a hyphen ends its word. */
static size_t word_end(const char *text, size_t at) {
    while (text[at] != '\0' && text[at] != ' ' && text[at] != '-') {
        at++;
    }
    return text[at] == '-' ? at + 1U : at;
}

float widest_word(const font *f, float size, float spacing, const char *text) {
    float widest = 0.0F;
    size_t at = 0U;
    while (text[at] != '\0') {
        const size_t end = word_end(text, at);
        widest = fmaxf(widest, text_width(f, size, spacing, &text[at], end - at));
        at = text[end] == ' ' ? end + 1U : end;
    }
    return widest;
}

int text_block(target *t, const font *f, float size, float spacing, float line, const char *text, book_rect r,
               bool centered, int max_lines) {
    int lines = 0;
    size_t at = 0U;
    while (text[at] != '\0' && lines < max_lines) {
        size_t end = word_end(text, at);
        for (;;) {
            size_t next = text[end] == ' ' ? end + 1U : end;
            if (text[next] == '\0') {
                break;
            }
            next = word_end(text, next);
            if (text_width(f, size, spacing, &text[at], next - at) > r.w) {
                break;
            }
            end = next;
        }
        if (t != NULL) {
            const float w = text_width(f, size, spacing, &text[at], end - at);
            text_path(t, f, size, spacing, line, &text[at], end - at, centered ? r.x + (r.w - w) / 2.0F : r.x,
                      r.y + (float)lines * line);
        }
        lines++;
        at = text[end] == ' ' ? end + 1U : end;
    }
    return lines;
}
