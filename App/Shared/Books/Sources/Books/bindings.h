/**
 * @file bindings.h
 * @brief The 42 bindings: their decoration and the arrangement of their fronts.
 */
#ifndef BINDINGS_H
#define BINDINGS_H

#include "assets.h"
#include "rules.h"

/**
 * Width of the fold of a front in points. Words, labels, buttons and pictures start behind it; only material and patterns
 * cross it. The one exception is a cover printed over the whole front: where book_print_covers_fold() says so, it runs
 * through the fold up to the hinge, and light and shade of the fold lie on top of it.
 */
#define FOLD 34.0F
/** Fronts up to this height show no description and use smaller margins. */
#define SMALL_FRONT 430.0F

/** Row of the rules for fronts whose cover is printed over the whole area, behind those of the bindings. */
#define PRINTED_COVER (BOOK_BINDINGS + 1)

/** Tone of a printed area. */
typedef enum { NOTHING, GROUND, FAINT, SOFT, FOIL, INK, WHITE, BLACK } tone;

/** Color of a tone for a book. */
color book_tone_color(const design *d, tone k);

/** Lays the structure of the material over a surface. */
void book_paint_grain(target *t, material m);
/** Coarse linen on a part of the book. */
void book_paint_linen(target *t, book_rect r);
/** Paints what lies below lettering and picture, for the spine or the front. */
void book_paint_ground(target *t, const design *d, bool front);
/** Paints the drawn bindings, 21 to 42. */
void book_paint_drawing(target *t, const design *d, bool front);
/** Distance between the foot of the spine and its picture. */
float book_foot_height(const design *d);
/** Radius of the leather medallion for a side length. */
float book_medal_radius(const design *d, float side);
/**
 * Adds the large initial to the current path, turned around the middle of its box.
 * The canvas stays turned, so that an image can follow; the caller saves and restores it.
 * @param line   height of the box
 * @param center middle of the box
 * @param top    upper edge of the box
 */
book_rect book_initial_path(target *t, const design *d, float size, float line, float center, float top);
/** Width of the large initial. */
float book_initial_width(const design *d, float size);

/** Where everything on a front stands. */
typedef struct {
    book_rect area;       /**< Room inside the margins. */
    book_rect title;      /**< Box of the title together with its label. */
    float title_x, title_y, title_w; /**< Room of the lettering inside that box. */
    book_rect picture;    /**< Box of the picture, empty without one. */
    float size;           /**< Size of the title. */
    int title_lines;      /**< Most lines the title may take. */
    book_rect text;       /**< Window onto the description. */
    float text_full;      /**< Whole height of the description, 0 where a front is too small for it. */
    float actions_y;      /**< Upper edge of the buttons. */
    float band;           /**< Height of the paper band around the words. */
    book_rect sheet;      /**< Sheet for the contents, empty on a front without one. */
} arrangement;

/** Size and line height of the description. */
#define TEXT_SIZE 15.5F
#define TEXT_LINE 22.01F
/** Most lines of a description; far more than any podcast needs. */
#define TEXT_LINES 150

/** Lettering of the description. */
lettering book_text_lettering(void);
/** True when the words of the front stand in the middle. */
bool book_is_centered(const design *d);
/** Sizes title and picture until every word stays whole and everything fits onto the front. */
arrangement book_arrange(const design *d, float w, float h, float actions);
/** Paints picture, labels and title of a front. */
void book_paint_words_and_picture(target *t, const design *d, const arrangement *a);
/** Glues the sheet for the contents onto a front that has one. It lies above the light of the front. */
void book_paint_sheet(target *t, const design *d, const arrangement *a);
/** Paints material and cover of a front whose cover is printed over the whole area, everything below its words. */
void book_paint_print(target *t, const design *d, const arrangement *a);
/** Area of the close button. */
book_rect book_close_area(const design *d, float w, float h);

#endif
