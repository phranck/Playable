/**
 * @file draw.h
 * @brief Drawing primitives below the bindings: gradients as CSS defines them, images, soft shadows and text.
 */
#ifndef DRAW_H
#define DRAW_H

#include "book.h"
#include <plutovg.h>

/** Upper limit of color stops in one gradient. */
#define MAX_STOPS 12

/** Color with alpha, components 0 to 1, not premultiplied. */
typedef struct {
    float r, g, b, a;
} color;

/** A color at a position on a gradient, in points. */
typedef struct {
    float at;
    color c;
} stop;

/** A gradient; positions have to ascend. */
typedef struct {
    stop s[MAX_STOPS];
    int count;
    bool repeats;         /**< Starts again after the last stop. */
} gradient;

/** The image being painted. */
typedef struct {
    plutovg_surface_t *surface;
    plutovg_canvas_t *canvas; /**< Works in points. */
    uint32_t *px;
    int pw, ph;           /**< Size in pixels. */
    float w, h, scale;    /**< Size in points and pixels per point. */
} target;

/** Style of a ruled line, with the meaning CSS gives these names. */
typedef enum { LINE_SOLID, LINE_DOUBLE, LINE_DOTTED, LINE_DASHED, LINE_RIDGE } line_style;

/** Color from 0xRRGGBB with an alpha. */
color rgb(uint32_t hex, float alpha);
/** Black with an alpha of 0 to 255. */
color dark(int alpha);
/** White with an alpha of 0 to 255. */
color light(int alpha);

/** Appends a stop; a position before its predecessor moves up to it. */
void add_stop(gradient *g, float at, color c);

/** Opens a target on foreign memory and clears it. */
bool target_open(target *t, float w, float h, float scale, uint8_t *pixels);
/** Releases a target; the pixels stay. */
void target_close(target *t);

/** Fills a rectangle with one color. */
void fill(target *t, book_rect r, color c);
/** Linear gradient over a rectangle; the angle is that of CSS, 0 upwards and 90 to the right. */
void fill_linear(target *t, book_rect r, float degrees, const gradient *g);
/** Length of the gradient line of fill_linear(), for stops given as a share. */
float linear_length(book_rect r, float degrees);
/** Repeating tile with a dot in its center, offset by ox and oy, as an elliptic radial gradient. */
void fill_dots(target *t, book_rect r, float ox, float oy, float tw, float th, const gradient *g);
/** Soft shadow of a rectangle turned around its center. The blur is that of CSS. */
void fill_shadow(target *t, book_rect r, float degrees, float blur, color c);

/** Outlines of a rectangle, drawn inside of it. */
void frame(target *t, book_rect r, float width, line_style style, color c);

/** Area-averaged copy of an image, cut to cover w by h pixels. NULL when memory runs out. */
plutovg_surface_t *resized(plutovg_surface_t *image, int w, int h);
/** Fills the current path of the canvas with an image covering a rectangle, in the canvas coordinates. */
void fill_image(target *t, plutovg_surface_t *image, book_rect r, float opacity);
/** Copies an image onto a rectangle; its upper edge runs out over fade points. */
void place_image(target *t, plutovg_surface_t *image, book_rect r, float opacity, float fade);
/** Strip of a repeating texture along the upper or lower edge. As a mask it removes what the texture leaves free. */
void edge_strip(target *t, plutovg_surface_t *image, float offset, float width, float height, bool bottom, bool mask);

/** A loaded font. */
typedef struct font font;
/** Opens a font on a private copy of the data. */
font *font_open(const uint8_t *data, size_t size);
/** Closes a font. */
void font_close(font *f);
/** Width of a run of text including kerning and letter spacing. */
float text_width(const font *f, float size, float spacing, const char *text, size_t length);
/** Height of capital letters in points. */
float text_capital(const font *f, float size);
/** Adds a run of text to the current path, its line box starting at x and y with the given line height. */
void text_path(target *t, const font *f, float size, float spacing, float line, const char *text, size_t length, float x,
               float y);
/** Longest beginning of the text, in bytes, that fits a width. */
size_t text_fit(const font *f, float size, float spacing, const char *text, float width);
/** Breaks text into lines of a width; draws them when t is given. Returns the number of lines. */
int text_block(target *t, const font *f, float size, float spacing, float line, const char *text, book_rect r,
               bool centered, int max_lines);
/** Width of the widest single word. */
float widest_word(const font *f, float size, float spacing, const char *text);

#endif
