/**
 * @file draw.h
 * @brief Drawing primitives below the bindings: gradients as CSS defines them, images, soft shadows and text.
 */
#ifndef DRAW_H
#define DRAW_H

#include "book.h"
#include <plutovg.h>
#include <string.h>

/** Upper limit of color stops in one gradient. */
#define MAX_STOPS 12
/** Number of elements of an array. */
#define COUNT(a) ((int)(sizeof(a) / sizeof((a)[0])))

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
    bool pale;            /**< The book is light, so its threads cast only thin shadows. */
} target;

/** Style of a ruled line, with the meaning CSS gives these names. */
typedef enum { LINE_SOLID, LINE_DOUBLE, LINE_DOTTED, LINE_DASHED, LINE_RIDGE } line_style;

/** Color from 0xRRGGBB with an alpha. */
color book_rgb(uint32_t hex, float alpha);
/** Black with an alpha of 0 to 255. */
color book_dark(int alpha);
/** White with an alpha of 0 to 255. */
color book_light(int alpha);
/** The same color with another alpha. */
color book_faded(color c, float alpha);
/** Mixture of two opaque colors, share is that of the first one. */
color book_mixed(color a, color b, float share);

/** Appends a stop; a position before its predecessor moves up to it. */
void book_add_stop(gradient *g, float at, color c);
/** Appends a stripe of one color with slightly soft edges, so that slanted ones do not look jagged. */
void book_add_stripe(gradient *g, float from, float to, color c);

/** Opens a target on foreign memory and clears it. */
bool book_target_open(target *t, float w, float h, float scale, uint8_t *pixels);
/** Releases a target; the pixels stay. */
void book_target_close(target *t);
/** The whole area of a target. */
book_rect book_whole(const target *t);
/** The same rectangle, larger by a distance on all sides. */
book_rect book_grown(book_rect r, float by);

/** Turns everything drawn from now on around a point, clockwise. */
void book_turn(target *t, float x, float y, float degrees);
/** Fills the current path. */
void book_pour(target *t, color c);
/** Strokes the current path. */
void book_trace(target *t, float width, color c);
/** Fills a rectangle with one color. */
void book_fill(target *t, book_rect r, color c);
/** Fills a rectangle with rounded corners. */
void book_fill_round(target *t, book_rect r, float radius, color c);
/** Linear gradient over a rectangle; the angle is that of CSS, 0 upwards and 90 to the right. */
void book_fill_linear(target *t, book_rect r, float degrees, const gradient *g);
/** The same from a plain list of stops. */
void book_ramp(target *t, book_rect r, float degrees, const stop *s, int n);
/** Length of the gradient line of book_fill_linear(), for stops given as a share. */
float book_linear_length(book_rect r, float degrees);

/** One tile of a repeating pattern of dots. */
typedef struct {
    float x, y, w, h;     /**< Place of the first tile inside the rectangle and its size. */
    float middle;         /**< Height of the dot inside the tile as a share, 0.5 in the middle and 1 at the foot. */
    bool stretched;       /**< The dot takes the proportions of the tile instead of being round. */
} tile;

/** Repeats a radial gradient over a rectangle. */
void book_fill_tiles(target *t, book_rect r, const tile *k, const gradient *g);
/** Soft shadow of a rounded rectangle turned around its center. The blur is that of CSS. */
void book_fill_shadow(target *t, book_rect r, float radius, float degrees, float blur, color c);
/** Horizontal line of a thickness, its upper left end at x and y. */
void book_rule_line(target *t, float x, float y, float length, float width, line_style style, color c);
/** Outlines of a rectangle, drawn inside of it. A ridge has no round corners. */
void book_draw_frame(target *t, book_rect r, float radius, float width, line_style style, color c);

/** A decoded image together with its reduced copies, which keep painting it small fast. */
typedef struct picture picture;
/** Takes over a surface. Returns NULL and releases it when memory runs out or there is none. */
picture *book_picture_open(plutovg_surface_t *surface);
/** Releases a picture. */
void book_picture_close(picture *p);
/** Height of a picture divided by its width. */
float book_picture_ratio(const picture *p);
/** How much a picture changes along its rows around a height from 0 to 1. The result lies between 0 and 1, where 0 is one color. */
float book_picture_unrest(const picture *p, float height);

/** Fills the current path of the canvas with an image covering a rectangle, in the canvas coordinates. */
void book_fill_image(target *t, const picture *image, book_rect r, float opacity);
/** Copies an image onto a rectangle that may stick out of the target. It is gone at the height clear and complete at full. */
void book_place_image(target *t, const picture *image, book_rect r, float opacity, float clear, float full);
/** Two positions between which an image comes into sight: gone at clear and complete at full. */
typedef struct {
    float clear, full;
} fade;
/** The same as book_place_image(), fading across from the left or the right as well as downwards. */
void book_blend_image(target *t, const picture *image, book_rect r, float opacity, fade across, fade down);
/** The same in the tones between two colors, from the darkest to the lightest place of the image. */
void book_tone_image(target *t, const picture *image, book_rect r, float opacity, fade across, fade down, color dark, color pale);
/** Repeats an image over a rectangle; tile is the place and size of one repetition. */
void book_fill_texture(target *t, const picture *image, book_rect r, book_rect tile);
/** Strip of a repeating texture along the upper or lower edge. As a mask it removes what the texture leaves free. */
void book_edge_strip(target *t, const picture *image, float offset, float width, float height, bool bottom, bool mask);

/** Pixel columns or rows whose centers lie between two positions, cut to a limit. */
void book_pixel_range(float from, float size, float scale, int limit, int *first, int *last);
/** Opacity of 0 to 255 below which a color leaves no trace. */
#define CLEAR 0.25F

/** The four components of a premultiplied color, 0 to 255 in the order of memory: blue, green, red, opacity. */
typedef float premul __attribute__((ext_vector_type(4)));
/** The same as bytes. */
typedef uint8_t bytes __attribute__((ext_vector_type(4)));

/** Reads a pixel. */
static inline premul load(const void *pixel) {
    bytes v;
    memcpy(&v, pixel, sizeof v);
    return __builtin_convertvector(v, premul);
}

/** Writes a pixel, rounded. */
static inline void store(void *pixel, premul c) {
    const bytes v = __builtin_convertvector(c + 0.5F, bytes);
    memcpy(pixel, &v, sizeof v);
}

/** Puts a premultiplied color over a pixel. Every pixel passes here, so it is compiled in place. */
static inline void blend(uint32_t *d, premul c) {
    if (c.w >= CLEAR) {
        store(d, c + load(d) * (1.0F - c.w / 255.0F));
    }
}

/** A loaded font. */
typedef struct font font;
/** Opens a font on a private copy of the data. */
font *book_font_open(const uint8_t *data, size_t size);
/** Closes a font. */
void book_font_close(font *f);
/** Names the font that stands in for characters missing in this one, or NULL. */
void book_font_link(font *f, const font *next);

/** A font in a size. */
typedef struct {
    const font *face;
    float size, spacing;  /**< Size and additional room between two characters, in points. */
} lettering;

/** Reads the next character of UTF-8 text; broken bytes count as one replacement character each. */
int book_next_char(const char *text, size_t length, size_t *at);
/** Copies text without the characters that no font has and with single spaces, cut to the room. */
void book_text_clean(const font *f, const char *text, char *out, size_t room);
/** Width of a run of text including kerning and letter spacing. */
float book_text_width(const lettering *l, const char *text, size_t length);
/** Height of capital letters in points. */
float book_text_capital(const lettering *l);
/** Adds a run of text to the current path, its line box starting at x and y with the given line height. */
void book_text_path(target *t, const lettering *l, float line, const char *text, size_t length, float x, float y);
/** Adds one line, shortened with an ellipsis when it is wider than the room. The box starts at x and y. */
void book_text_line(target *t, const lettering *l, float line, const char *text, float room, float x, float y);
/** Width of the line that book_text_line() draws. */
float book_text_line_width(const lettering *l, const char *text, float room);
/** Breaks text into lines of a width; adds them to the path when t is given. Returns the number of lines. */
int book_text_block(target *t, const lettering *l, float line, const char *text, book_rect r, bool centered, int max_lines);
/** Width of the widest single word. */
float book_widest_word(const lettering *l, const char *text);

#endif
