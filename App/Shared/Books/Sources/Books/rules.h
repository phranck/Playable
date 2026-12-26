/**
 * @file rules.h
 * @brief What makes every book unique: its binding, its font and its measures, all taken from its permanent identifier.
 */
#ifndef RULES_H
#define RULES_H

#include "draw.h"

/** The bindings. Their order and number stay the same forever. */
typedef enum {
    LINEN = 1, HALF_LINEN, LEATHER, TITLE_PLATE, COLOR_FIELDS, PAPER_BAND, CIRCLES, STRIPES, MARBLED, WRAPAROUND,
    ORNAMENTAL_FRAME, NOTEBOOK, INITIAL, DOTS, VOICE, LEATHER_CORNERS, WAVES, CHECKS, RAYS, PINSTRIPES,
    FILM_STRIP, STAVES, BLUEPRINT, CONTOURS, STAR_CHART, NEWSPAPER, CIRCUIT, HERRINGBONE, ART_DECO, TRIANGLES,
    PIXELS, PLAYING_FIELD, RACING_STRIPES, VINES, TILES, THREAD_SEWN, HALFTONE, MOUNTAINS, FILE_FOLDER, SKYLINE,
    AIRMAIL, CONFETTI
} binding;

/** Surface structure of the binding material. */
typedef enum { PLAIN, PLAIN_TOO, WOVEN, RIBBED, GRAINED } material;

/** Longest title and description in bytes. More would never fit onto a book. */
#define TITLE_BYTES 800
#define TEXT_BYTES 12000

/** Everything one book needs while it is painted. */
typedef struct {
    const book_info *info;
    char title[TITLE_BYTES];   /**< Title without characters nobody can draw. */
    char text[TEXT_BYTES];     /**< Description, cleaned in the same way, below a line for the creator that ends with a line feed. */
    int binding;               /**< One of ::binding. */
    book_print print;          /**< How the front shows the cover. */
    book_asset face;           /**< Font of the title. */
    float size, spacing, title_top;
    material grain;
    float q[6];                /**< Measures of the binding, counted from 1 as in the table of rules.c. */
    color ground, ink;         /**< Colors of the podcast. */
    uint32_t label, label_ink; /**< Colors of the title where it stands on paper, otherwise those of the podcast. */
    color faint, soft, foil;   /**< The lettering color in three strengths, on a light book a deep tone of its own color. */
    bool pale;                 /**< The book is light. */
} design;

/** Fixed number for an identifier and the name of a property, which starts with a hyphen in most cases. */
uint32_t book_number(const char *id, const char *name);
/** Number of the binding of a book: the assigned one, otherwise the one its identifier leads to. */
int book_binding_of(const book_info *book);
/** Collects everything that follows from the identifier. Title and description stay empty. */
design book_describe(const book_info *book);
/** True when the words of the front stand on paper instead of the color of the book. */
bool book_is_on_paper(const design *d);
/** True when the lettering of the spine reads from bottom to top. */
bool book_reads_up(const book_info *book);
/** True when the title is set in italics. */
bool book_is_italic(const design *d);

#endif
