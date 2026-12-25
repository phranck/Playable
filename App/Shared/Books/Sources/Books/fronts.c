/**
 * @file fronts.c
 * @brief How each binding arranges picture, title, description and buttons on its front.
 */
#include "bindings.h"
#include "exact.h"
#include "shapes.h"
#include <math.h>
#include <string.h>

/** Lines of the description shown at once; a half line more hints at the rest. */
#define TEXT_SHOWN 4
/** Line height of a title as a share of its size. */
#define TITLE_LINE 1.06F
/** No long word makes a title smaller than this. */
#define TITLE_LEAST 13.0F
/** Room between title and picture where the title stands upright. */
#define UPRIGHT_GAP 20.0F

/** How the free height is used. */
typedef enum { AT_TOP, ABOVE_TITLE, SPREAD, IN_MIDDLE } filling;

/** Where the picture stands. Those from CORNER on lie outside of the column of words. */
typedef enum { START, MIDDLE, END, AT_FOLD, FULL_WIDTH, NO_PICTURE, CORNER, WHOLE, ABOVE, BELOW, ON_FOOT, SUN } place;

/** Groups of title sizes. */
typedef enum { USUAL, GRAND, FRAMED, ON_LABEL, ON_TAG, UPRIGHT } title_size;

/** What lies below a title. */
typedef enum { NO_LABEL, PLATE, RULED, MASTHEAD, CLOTH, STRIP, TAG } label;

/** A line around a picture, or a shadow with an offset downwards. */
typedef struct {
    float reach;
    tone t;
} ring;
typedef struct {
    float y, blur, reach;
    int alpha;
} shadow;

/** Rules of one front. Distances are points, sizes shares of the front. 0 means the usual value. */
typedef struct {
    float margin[4];        /**< Top, right, bottom, left. */
    float small_margin[4];  /**< The same on small fronts. */
    float wide[2];          /**< Added to right and left as a share of the width. */
    filling fill;
    bool title_first, centered;
    title_size size;
    label label;
    place place;
    float w, h, ratio;      /**< Limits of the picture width as shares of width and height, and its proportions. */
    float around[4];        /**< Room around the picture: top, right, bottom, left. */
    shape shape;
    float radius, turn;
    ring rings[4];          /**< From the inside to the outside. */
    shadow shadow;
    float clear, full;      /**< The picture fades between these heights, as shares of its own. */
} front;

/** Thin line and shadow of a picture that is simply glued on. */
#define GLUED .radius = 2.0F, .rings = {{1, SOFT}}, .shadow = {2, 5, 0, 51}
/** The picture starts at the upper edge of the front. */
#define FLUSH (-1000.0F)

static const front FRONTS[BOOK_BINDINGS + 1] = {
    [LINEN] = {.margin = {58, 44, 40, 70}, .small_margin = {36, 28, 26, 50}, .fill = SPREAD, .title_first = true,
               .centered = true, .size = FRAMED, .place = MIDDLE, .w = 0.56F, .h = 0.40F, GLUED},
    [HALF_LINEN] = {.place = FULL_WIDTH, .h = 0.54F, .around = {FLUSH, 0, 4, 0}},
    [LEATHER] = {.margin = {60, 46, 42, 72}, .small_margin = {36, 28, 26, 50}, .fill = SPREAD, .title_first = true,
                 .centered = true, .size = FRAMED, .place = MIDDLE, .w = 0.52F, .h = 0.38F,
                 .rings = {{5, GROUND}, {7, FOIL}, {11, GROUND}, {12, FOIL}}},
    [TITLE_PLATE] = {.centered = true, .label = PLATE, .place = MIDDLE, .w = 0.74F, .h = 0.54F, GLUED},
    [COLOR_FIELDS] = {.title_first = true, .size = GRAND, .place = CORNER, .w = 0.62F, .h = 0.46F},
    [PAPER_BAND] = {.margin = {0, 0, 26, 0}, .title_first = true, .place = WHOLE},
    [CIRCLES] = {.fill = ABOVE_TITLE, .place = END, .w = 0.84F, .h = 0.58F, .around = {-14, -74, 0, 0}, .shape = OVAL,
                 .rings = {{10, FAINT}, {22, FAINT}}},
    [STRIPES] = {.place = START, .w = 0.60F, .h = 0.46F, .around = {8, 0, 14, 4}, .radius = 2, .turn = -4,
                 .shadow = {3, 9, 0, 102}},
    [MARBLED] = {.margin = {64, 50, 64, 78}, .small_margin = {38, 28, 38, 54}, .fill = IN_MIDDLE, .centered = true,
                 .size = ON_LABEL, .place = MIDDLE, .w = 0.46F, .h = 0.36F, GLUED},
    [WRAPAROUND] = {.fill = ABOVE_TITLE, .place = ABOVE, .clear = 1.0F, .full = 0.52F},
    [ORNAMENTAL_FRAME] = {.margin = {54, 48, 46, 74}, .small_margin = {36, 28, 26, 50}, .fill = IN_MIDDLE, .centered = true,
                          .size = FRAMED, .place = MIDDLE, .w = 0.50F, .h = 0.40F, .radius = 2},
    [NOTEBOOK] = {.title_first = true, .size = ON_LABEL, .label = RULED, .place = START, .w = 0.46F, .h = 0.36F,
                  .around = {6, 0, 4, 10}, .radius = 2, .turn = 2.5F, .rings = {{6, WHITE}}, .shadow = {2, 8, 5, 68}},
    [INITIAL] = {.fill = ABOVE_TITLE, .place = NO_PICTURE},
    [DOTS] = {.place = BELOW, .title_first = true, .clear = 0.0F, .full = 0.46F},
    [VOICE] = {.fill = ABOVE_TITLE, .place = START, .w = 0.42F, .h = 0.32F, .around = {12, 0, 0, 0}, GLUED},
    [LEATHER_CORNERS] = {.margin = {52, 48, 46, 76}, .small_margin = {36, 28, 26, 50}, .fill = SPREAD, .title_first = true,
                         .centered = true, .size = FRAMED, .place = MIDDLE, .w = 0.60F, .h = 0.42F, .radius = 2,
                         .rings = {{1, FOIL}, {6, GROUND}, {7, FOIL}}},
    [WAVES] = {.margin = {52, 0, 0, 0}, .title_first = true, .centered = true, .place = ON_FOOT, .w = 0.66F, .h = 0.50F,
               .ratio = 1.06F, .shape = ARCH, .rings = {{6, GROUND}, {8, FOIL}}},
    [CHECKS] = {.fill = IN_MIDDLE, .centered = true, .place = MIDDLE, .w = 0.58F, .h = 0.44F, .around = {8, 0, 14, 0},
                .radius = 14, .rings = {{9, GROUND}}, .shadow = {3, 8, 9, 68}},
    [RAYS] = {.margin = {52, 0, 0, 0}, .title_first = true, .centered = true, .place = SUN, .w = 0.66F, .h = 0.46F,
              .shape = OVAL, .rings = {{7, GROUND}, {9, FOIL}}},
    [PINSTRIPES] = {.margin = {60, 0, 0, 0}, .size = UPRIGHT, .place = START, .w = 1.0F, .h = 0.48F, GLUED},
    [FILM_STRIP] = {.margin = {46, 0.01F, 30, 0.01F}, .small_margin = {26, 28, 16, 60}, .wide = {0.11F, 0.18F}, .centered = true,
                    .place = MIDDLE, .w = 0.72F, .h = 0.50F, .radius = 3, .rings = {{3, BLACK}}},
    [STAVES] = {.fill = SPREAD, .title_first = true, .place = END, .w = 0.58F, .h = 0.42F, GLUED},
    [BLUEPRINT] = {.fill = IN_MIDDLE, .centered = true, .place = MIDDLE, .w = 0.58F, .h = 0.42F, .around = {12, 0, 0, 0},
                   .rings = {{1, FOIL}, {8, GROUND}, {9, FOIL}}},
    [CONTOURS] = {.fill = ABOVE_TITLE, .place = START, .w = 0.64F, .h = 0.46F, .shape = PEBBLE,
                  .rings = {{5, GROUND}, {6.5F, FOIL}}},
    [STAR_CHART] = {.margin = {50, 0, 0, 0}, .fill = ABOVE_TITLE, .centered = true, .place = MIDDLE, .w = 0.60F, .h = 0.42F,
                    .shape = OVAL, .rings = {{7, GROUND}, {8, FOIL}, {16, GROUND}, {17, SOFT}}},
    [NEWSPAPER] = {.margin = {48, 0, 0, 0}, .title_first = true, .centered = true, .label = MASTHEAD, .place = MIDDLE,
                   .w = 0.66F, .h = 0.46F, .rings = {{7, GROUND}}},
    [CIRCUIT] = {.fill = IN_MIDDLE, .place = START, .w = 0.56F, .h = 0.42F, .around = {10, 0, 14, 9}, .radius = 5,
                 .rings = {{7, GROUND}, {9, FOIL}}},
    [HERRINGBONE] = {.fill = IN_MIDDLE, .centered = true, .label = CLOTH, .place = MIDDLE, .w = 0.60F, .h = 0.44F, GLUED},
    [ART_DECO] = {.margin = {64, 46, 48, 74}, .fill = SPREAD, .title_first = true, .centered = true, .place = MIDDLE,
                  .w = 0.52F, .h = 0.38F, .shape = STEPPED},
    [TRIANGLES] = {.fill = ABOVE_TITLE, .place = FULL_WIDTH, .h = 0.52F, .around = {FLUSH, 0, 0, 0}, .shape = SLANT},
    [PIXELS] = {.fill = ABOVE_TITLE, .place = AT_FOLD, .w = 0.74F, .h = 0.52F, .around = {FLUSH, 0, 0, 0}, .shape = STEPS},
    [PLAYING_FIELD] = {.fill = ABOVE_TITLE, .centered = true, .place = MIDDLE, .w = 0.46F, .h = 0.36F, .shape = OVAL,
                       .rings = {{5, GROUND}, {7, FOIL}}},
    [RACING_STRIPES] = {.margin = {52, 0, 0, 0}, .fill = ABOVE_TITLE, .place = END, .w = 0.62F, .h = 0.44F,
                        .around = {0, 6, 0, 0}, .shape = OVAL, .rings = {{8, INK}}, .shadow = {2, 8, 8, 68}},
    [VINES] = {.margin = {44, 0.01F, 30, 0.01F}, .wide = {0.15F, 0.21F}, .fill = ABOVE_TITLE, .centered = true, .place = MIDDLE,
               .w = 0.48F, .h = 0.36F, .ratio = 1.16F, .shape = OVAL, .rings = {{5, GROUND}, {6.5F, FOIL}}},
    [TILES] = {.fill = ABOVE_TITLE, .place = START, .w = 0.66F, .h = 0.48F, .shape = LEAF, .rings = {{8, GROUND}}},
    [THREAD_SEWN] = {.margin = {0, 0, 0, 0.01F}, .small_margin = {26, 16, 16, 54}, .wide = {0, 0.19F}, .fill = SPREAD,
                     .title_first = true, .label = STRIP, .place = START, .w = 0.62F, .h = 0.44F, .rings = {{1, SOFT}},
                     .shadow = {2, 5, 0, 51}},
    [HALFTONE] = {.fill = SPREAD, .title_first = true, .place = AT_FOLD, .w = 0.76F, .h = 0.50F, .shape = TONGUE,
                  .rings = {{9, SOFT}}},
    [MOUNTAINS] = {.fill = ABOVE_TITLE, .place = FULL_WIDTH, .h = 0.52F, .around = {FLUSH, 0, 0, 0}, .clear = 1.0F,
                   .full = 0.64F},
    [FILE_FOLDER] = {.margin = {0, 58, 0, 0}, .title_first = true, .size = ON_TAG, .label = TAG, .place = START, .w = 0.56F,
                     .h = 0.42F, .around = {12, 0, 8, 4}, .radius = 2, .turn = -2, .rings = {{7, WHITE}}, .shadow = {2, 8, 6, 68}},
    [SKYLINE] = {.fill = ABOVE_TITLE, .place = START, .w = 0.60F, .h = 0.44F, .around = {9, 0, 0, 9}, .radius = 3,
                 .rings = {{7, GROUND}, {9, FOIL}}},
    [AIRMAIL] = {.margin = {46, 34, 40, 62}, .fill = ABOVE_TITLE, .place = END, .w = 0.50F, .h = 0.38F, .shape = STAMP},
    [CONFETTI] = {.fill = ABOVE_TITLE, .place = START, .w = 0.66F, .h = 0.46F, .around = {10, 0, 0, 10}, .shape = OVAL,
                  .turn = -5, .rings = {{8, GROUND}, {11, FOIL}}},
};

/**
 * Smallest size, share of the width and largest size of a title, on usual and on small fronts. The fourth number
 * is a share of the width too: divided by the characters of the longest word it is the most a title may have.
 */
static const float SIZES[][2][4] = {
    [USUAL] = {{26, 0.094F, 40, 1.18F}, {18, 0.086F, 28, 1.12F}},
    [GRAND] = {{26, 0.12F, 54, 1.22F}, {26, 0.12F, 54, 1.22F}},
    [FRAMED] = {{20, 0.09F, 40, 0.90F}, {17, 0.084F, 26, 0.84F}},
    [ON_LABEL] = {{18, 0.074F, 32, 0.84F}, {18, 0.074F, 32, 0.84F}},
    [ON_TAG] = {{19, 0.07F, 29, 0.84F}, {18, 0.086F, 28, 1.12F}},
    [UPRIGHT] = {{34, 0.13F, 58, 0}, {18, 0.086F, 28, 1.12F}},
};

/** Room inside a label: top, right, bottom, left. */
static const float INSETS[][4] = {
    [NO_LABEL] = {0, 0, 0, 0}, [PLATE] = {13, 22, 14, 22}, [RULED] = {16, 16, 18, 16}, [MASTHEAD] = {13, 0, 14, 0},
    [CLOTH] = {9, 16, 11, 16}, [STRIP] = {9, 15, 11, 15},  [TAG] = {16, 14, 12, 14},
};

lettering book_text_lettering(void) { return (lettering){book_asset_font(BOOK_ASSET_TEXT), TEXT_SIZE, 0.0F}; }

bool book_is_centered(const design *d) { return FRONTS[d->binding].centered; }

/** Lettering of the title in a size. */
static lettering title_lettering(const design *d, float size) {
    return (lettering){book_asset_font(d->face), size, d->spacing};
}

/** Room inside the margins of a front. */
static book_rect area_of(const design *d, float w, float h, bool small) {
    static const float usual[2][4] = {{40, 30, 30, 56}, {26, 16, 16, 42}};
    const front *f = &FRONTS[d->binding];
    float m[4];
    for (int i = 0; i < 4; i++) {
        m[i] = f->margin[i] > 0.0F && !(small && i == 2) ? f->margin[i] : usual[small ? 1 : 0][i];
        if (small && f->small_margin[i] > 0.0F) {
            m[i] = f->small_margin[i];
        } else if (i % 2 == 1) {
            m[i] += w * f->wide[i / 2];
        }
    }
    if (d->binding == NOTEBOOK) {
        m[1] = d->q[1] + d->q[2] + (small ? 8.0F : 20.0F);
    } else if (d->binding == PLAYING_FIELD) {
        // The picture lies in the center circle of the field
        m[0] = 0.36F * h - fminf(0.23F * w, 0.18F * h);
    } else if (d->binding == HALF_LINEN && small) {
        m[3] = fmaxf(m[3], d->q[1] + 12.0F);
    }
    return (book_rect){m[3], m[0], fmaxf(w - m[1] - m[3], 1.0F), fmaxf(h - m[0] - m[2], 1.0F)};
}

/** Room around the lettering of the title: top, right, bottom, left. */
static void insets_of(const design *d, bool small, float out[4]) {
    static const float ruled[4] = {10, 10, 12, 10};
    const front *f = &FRONTS[d->binding];
    memcpy(out, small && f->label == RULED ? ruled : INSETS[f->label], 4U * sizeof *out);
    if (small && (d->binding == LEATHER || d->binding == WAVES || d->binding == RAYS)) {
        out[1] = 14.0F;
        out[3] = 14.0F;
    } else if (d->binding == COLOR_FIELDS || d->binding == DOTS) {
        out[1] = d->binding == DOTS ? 30.0F : 24.0F;
    } else if (d->binding == STAVES || d->binding == HALFTONE) {
        out[1] = 26.0F;
    }
}

/** Counts the characters of a text and those of its longest word. */
static int count_chars(const char *text, int *longest) {
    const size_t length = strlen(text);
    int n = 0;
    int word = 0;
    *longest = 1;
    for (size_t at = 0U; at < length; n++) {
        const int c = book_next_char(text, length, &at);
        word = c == ' ' || c == '-' ? 0 : word + 1;
        *longest = word > *longest ? word : *longest;
    }
    return n;
}

/** Height of a picture of a width. */
static float picture_height(const design *d, float w, float h) {
    const front *f = &FRONTS[d->binding];
    if (f->place == FULL_WIDTH) {
        return h * f->h;
    }
    // The photo has a white border: 8 on three sides and 26 below
    return d->binding == STRIPES ? w + 18.0F : w * (f->ratio > 0.0F ? f->ratio : 1.0F);
}

/** Heights of the column, from which everything else follows. */
typedef struct {
    float gap, title, picture, text, actions;
    int parts;
} column;

/** Whole height of the column. */
static float column_height(const column *c) {
    return c->title + c->picture + c->text + c->actions + c->gap * (float)(c->parts - 1);
}

/** Measures the column at the current sizes. */
static column measure(const design *d, const arrangement *a, bool small, const float in[4], float actions, float shown) {
    const front *f = &FRONTS[d->binding];
    column c;
    memset(&c, 0, sizeof c);
    c.gap = d->binding == PAPER_BAND ? (small ? 8.0F : 11.0F) : small ? 9.0F : 16.0F;
    c.actions = actions;
    c.parts = 1;
    if (f->size != UPRIGHT) {
        const lettering l = title_lettering(d, a->size);
        const int lines = book_text_block(NULL, &l, 0.0F, d->title, (book_rect){0.0F, 0.0F, a->title_w, 0.0F}, false, a->title_lines);
        c.title = (float)lines * TITLE_LINE * a->size + in[0] + in[2] - (f->label == PLATE ? 44.0F : 0.0F);
        c.parts++;
    }
    if (f->place < NO_PICTURE) {
        c.picture = a->picture.h + f->around[2] + (f->around[0] > FLUSH ? f->around[0] : -a->area.y);
        c.parts++;
    }
    if (shown > 0.0F) {
        c.text = shown;
        c.parts++;
    }
    return c;
}

/** Places everything from top to bottom. */
static void stack(const design *d, arrangement *a, const column *c, const float in[4], float width) {
    const front *f = &FRONTS[d->binding];
    const float room = fmaxf(0.0F, a->area.h - column_height(c));
    const float between = c->gap + (f->fill == SPREAD && c->parts > 1 ? room / (float)(c->parts - 1) : 0.0F);
    float y = a->area.y + (f->fill == IN_MIDDLE ? room / 2.0F : 0.0F);
    for (int step = 0; step < 2; step++) {
        const bool title = (step == 0) == f->title_first;
        if (title && f->size != UPRIGHT) {
            y += f->fill == ABOVE_TITLE ? room : 0.0F;
            const float top = f->label == PLATE ? y - 44.0F : y;
            a->title.y = top;
            a->title.h = c->title + (f->label == PLATE ? 44.0F : 0.0F);
            a->title_y = top + in[0];
            y += c->title + between;
        } else if (!title && f->place < NO_PICTURE) {
            const float above = f->around[0] > FLUSH ? f->around[0] : -a->area.y;
            const float left = a->area.x + f->around[3];
            a->picture.y = y + above;
            switch (f->place) {
            case MIDDLE:
                a->picture.x = a->area.x + (a->area.w - a->picture.w) / 2.0F;
                break;
            case END:
                a->picture.x = a->area.x + a->area.w - f->around[1] - a->picture.w;
                break;
            case AT_FOLD:
                a->picture.x = FOLD;
                break;
            case FULL_WIDTH:
                a->picture.x = d->binding == HALF_LINEN ? fmaxf(d->q[1], FOLD) : FOLD;
                a->picture.w = width - a->picture.x;
                break;
            default:
                a->picture.x = left;
                break;
            }
            y += c->picture + between;
        }
    }
    a->text = (book_rect){a->area.x, y, a->area.w, c->text};
    y += c->text > 0.0F ? c->text + between : 0.0F;
    a->actions_y = y;
}

/** Places a picture that does not belong to the column, out of the way of the words. */
static void place_apart(const design *d, arrangement *a, float w, float h, float below) {
    const front *f = &FRONTS[d->binding];
    const float ratio = f->ratio > 0.0F ? f->ratio : 1.0F;
    float s = fminf(f->w * w, f->h * h);
    if (f->place == SUN) {
        while (s > 90.0F && 0.71F * h - s / 2.0F - 9.0F < below) {
            s *= 0.95F;
        }
        a->picture = (book_rect){0.53F * w - s / 2.0F, 0.71F * h - s / 2.0F, s, s};
    } else if (f->place == ON_FOOT || f->place == CORNER) {
        const float lines = f->place == CORNER ? 0.0F : 9.0F;
        while (s > 90.0F && h - s * ratio - lines < below) {
            s *= 0.95F;
        }
        a->picture = (book_rect){f->place == CORNER ? w - s : w / 2.0F + 14.0F - s / 2.0F, h - s * ratio, s, s * ratio};
    } else if (f->place == WHOLE) {
        // The whole picture, as large as it fits
        const float k = book_picture_ratio(book_cover_picture());
        const float side = fminf(w - FOLD, h / k);
        a->picture = (book_rect){FOLD, 0.0F, side, side * k};
    } else if (f->place != NO_PICTURE) {
        const float high = fminf(w, 0.76F * h);
        a->picture = (book_rect){FOLD, f->place == ABOVE ? 0.0F : h - high, w - FOLD, high};
    }
}

arrangement book_arrange(const design *d, float w, float h, float actions) {
    const front *f = &FRONTS[d->binding];
    const bool small = h <= SMALL_FRONT;
    const float *size = SIZES[f->size][small ? 1 : 0];
    int longest = 1;
    const int chars = count_chars(d->title, &longest);
    arrangement a;
    memset(&a, 0, sizeof a);
    float in[4];
    insets_of(d, small, in);
    a.area = area_of(d, w, h, small);
    a.title_lines = 9;
    a.title_w = fmaxf(a.area.w - in[1] - in[3], 1.0F);
    a.size = fmaxf(size[0], fminf(size[1] * w, size[2])) * (chars > 24 ? 0.68F : chars > 14 ? 0.84F : 1.0F);
    const float most = size[3] > 0.0F ? size[3] * w / (float)longest : 1.4F * h / fmaxf((float)chars, 1.0F);
    a.size = fminf(a.size, fmaxf(most, TITLE_LEAST));
    for (int i = 0; i < 30 && a.size > TITLE_LEAST; i++) {
        const lettering l = title_lettering(d, a.size);
        if (f->size == UPRIGHT ? book_text_width(&l, d->title, strlen(d->title)) <= 0.78F * h
                               : book_widest_word(&l, d->title) <= a.title_w - 3.0F) {
            break;
        }
        a.size *= 0.95F;
    }
    if (f->size == UPRIGHT) {
        const float wide = TITLE_LINE * a.size;
        const lettering l = title_lettering(d, a.size);
        a.title = (book_rect){a.area.x, a.area.y, wide, book_text_line_width(&l, d->title, 0.78F * h)};
        a.area.x += wide + (small ? 9.0F : UPRIGHT_GAP);
        a.area.w = fmaxf(a.area.w - wide - (small ? 9.0F : UPRIGHT_GAP), 1.0F);
    }
    if (f->place < NO_PICTURE) {
        const bool less = small && f->size == FRAMED;
        a.picture.w = f->place == FULL_WIDTH ? w - FOLD : fminf((less ? 0.44F : f->w) * w, (less ? 0.30F : f->h) * h);
        a.picture.w = f->size == UPRIGHT ? fminf(a.picture.w, a.area.w) : a.picture.w;
        a.picture.w = d->binding == AIRMAIL ? fmaxf(floorf(a.picture.w / 20.0F) * 20.0F, 40.0F) : a.picture.w;
        a.picture.h = picture_height(d, a.picture.w, h);
    }
    float shown = 0.0F;
    if (!small) {
        const lettering l = book_text_lettering();
        const int lines = book_text_block(NULL, &l, 0.0F, d->text, a.area, false, TEXT_LINES);
        a.text_full = TEXT_LINE * (float)lines;
        shown = lines > TEXT_SHOWN ? TEXT_LINE * ((float)TEXT_SHOWN + 0.5F) : a.text_full;
    }
    column c = measure(d, &a, small, in, actions, shown);
    const float frame = d->binding == PAPER_BAND ? (small ? 26.0F : 38.0F) : 0.0F;
    // First picture and title give way in turn, as designed. What is still too high after that loses lines
    for (int i = 0; i < 80 && column_height(&c) + frame > a.area.h + 1.0F; i++) {
        const bool shrinks = f->place < NO_PICTURE && a.picture.h > 24.0F;
        if (shrinks && (i % 3 < 2 || (i >= 16 && shown < 2.0F * TEXT_LINE))) {
            a.picture.h *= 0.93F;
            a.picture.w *= f->place == FULL_WIDTH ? 1.0F : 0.93F;
        } else if (a.size > 15.0F && f->size != UPRIGHT) {
            a.size *= 0.95F;
        } else if (i >= 16 && shown > 2.0F * TEXT_LINE) {
            shown = TEXT_LINE * (floorf(shown / TEXT_LINE - 1.0F) + 0.5F);
        } else if (i >= 16 && a.title_lines > 1) {
            a.title_lines--;
        }
        c = measure(d, &a, small, in, actions, shown);
    }
    if (d->binding == PAPER_BAND) {
        a.band = column_height(&c) + frame;
        a.area.y += fmaxf(0.0F, a.area.h - a.band) + (small ? 12.0F : 18.0F);
        a.area.h = column_height(&c);
    }
    stack(d, &a, &c, in, w);
    if (f->size != UPRIGHT) {
        const lettering l = title_lettering(d, a.size);
        const bool wraps = f->label == NO_LABEL || f->label == RULED || f->label == MASTHEAD;
        const float text = wraps ? a.title_w : fminf(book_text_width(&l, d->title, strlen(d->title)) + 0.5F, a.title_w);
        a.title.w = text + in[1] + in[3];
        a.title.x = f->centered ? a.area.x + (a.area.w - a.title.w) / 2.0F : a.area.x;
        a.title_x = a.title.x + in[3];
        a.title_w = text;
    }
    if (f->place > NO_PICTURE) {
        place_apart(d, &a, w, h, a.actions_y + actions + 12.0F);
    }
    return a;
}

/** The picture with its shadow and the lines around it. */
static void paint_picture(target *t, const design *d, book_rect r) {
    const front *f = &FRONTS[d->binding];
    const picture *cover = book_cover_picture();
    const float radius = d->binding == LEATHER ? book_medal_radius(d, r.w) : f->radius;
    if (r.w <= 1.0F || r.h <= 1.0F) {
        return;
    }
    if (d->binding == HALF_LINEN) {
        book_fill(t, (book_rect){r.x, r.y + r.h, r.w, 2.0F}, d->foil);
    }
    plutovg_canvas_save(t->canvas);
    if (d->binding == HALFTONE) {
        // The ring is cut off at the fold
        plutovg_canvas_clip_rect(t->canvas, FOLD, 0.0F, t->w, t->h);
    }
    if (f->shadow.alpha > 0) {
        const double a = (double)f->turn * PI / 180.0;
        const book_rect s = book_grown(r, f->shadow.reach);
        book_fill_shadow(t, (book_rect){s.x - f->shadow.y * (float)book_sine(a), s.y + f->shadow.y * (float)book_cosine(a), s.w, s.h},
                         f->shape == OVAL ? s.w / 2.0F : radius, f->turn, f->shadow.blur, book_dark(f->shadow.alpha));
    }
    if (f->turn < 0.0F || f->turn > 0.0F) {
        book_turn(t, r.x + r.w / 2.0F, r.y + r.h / 2.0F, f->turn);
    }
    for (int i = COUNT(f->rings) - 1; i >= 0; i--) {
        if (f->rings[i].t != NOTHING) {
            book_shape_path(t, f->shape, r, radius, f->rings[i].reach);
            book_pour(t, book_tone_color(d, f->rings[i].t));
        }
    }
    if (d->binding == STRIPES) {
        book_fill_round(t, r, radius, book_light(255));
        r = (book_rect){r.x + 8.0F, r.y + 8.0F, r.w - 16.0F, r.h - 34.0F};
        plutovg_canvas_rect(t->canvas, r.x, r.y, r.w, r.h);
        book_fill_image(t, cover, r, 1.0F);
    } else if (f->shape == STAMP) {
        book_shape_path(t, STAMP, r, 0.0F, 0.0F);
        book_pour(t, book_rgb(0xFDFCF7U, 1.0F));
        r = book_grown(r, -9.0F);
        plutovg_canvas_rect(t->canvas, r.x, r.y, r.w, r.h);
        book_fill_image(t, cover, r, 1.0F);
    } else if (f->clear > 0.0F || f->full > 0.0F) {
        book_place_image(t, cover, r, 1.0F, r.y + f->clear * r.h, r.y + f->full * r.h);
    } else {
        book_shape_path(t, f->shape, r, radius, 0.0F);
        book_fill_image(t, cover, r, 1.0F);
    }
    if (d->binding == CHECKS) {
        book_draw_frame(t, book_grown(r, 5.0F), radius + 5.0F, 2.0F, LINE_DASHED, d->foil);
    }
    plutovg_canvas_restore(t->canvas);
}

/** Upper edge of the line of the initial, and the least distance of its accent from the edge of the book. */
#define INITIAL_TOP 28.0F
#define INITIAL_EDGE 8.0F

/** How far the initial has to move down so that the accent on it stays below the upper edge. */
static float accent_fall(target *t, const design *d, float size, float center) {
    plutovg_matrix_t m;
    plutovg_rect_t reach = {0.0F, INITIAL_EDGE * t->scale, 0.0F, 0.0F};
    plutovg_canvas_save(t->canvas);
    (void)book_initial_path(t, d, size, 0.8F * size, center, INITIAL_TOP);
    plutovg_canvas_get_matrix(t->canvas, &m);
    plutovg_path_t *path = plutovg_path_clone(plutovg_canvas_get_path(t->canvas));
    if (path != NULL) {
        plutovg_path_transform(path, &m);
        (void)plutovg_path_extents(path, &reach, true);
        plutovg_path_destroy(path);
    }
    plutovg_canvas_new_path(t->canvas);
    plutovg_canvas_restore(t->canvas);
    return fmaxf(0.0F, INITIAL_EDGE - reach.y / t->scale);
}

/** The large initial shows the picture. It gives way to the title instead of lying under it. */
static void paint_initial(target *t, const design *d, float title_y) {
    const bool small = t->h <= SMALL_FRONT;
    const double a = fabs((double)d->q[4]) * PI / 180.0;
    float size = small ? fminf(0.96F * t->w, 0.66F * t->h) : fminf(1.18F * t->w, 0.86F * t->h);
    float width = book_initial_width(d, size);
    float fall = accent_fall(t, d, size, 42.0F + width / 2.0F);
    for (int i = 0; i < 40; i++) {
        const float line = 0.8F * size;
        const float high = line * (float)book_cosine(a) + width * (float)book_sine(a);
        if (line <= 80.0F || INITIAL_TOP + fall + (line + high) / 2.0F <= title_y - 10.0F) {
            break;
        }
        size *= 0.95F;
        width = book_initial_width(d, size);
        fall = accent_fall(t, d, size, 42.0F + width / 2.0F);
    }
    plutovg_canvas_save(t->canvas);
    plutovg_canvas_clip_rect(t->canvas, FOLD, 0.0F, t->w, t->h);
    book_rect r = book_initial_path(t, d, size, 0.8F * size, 42.0F + width / 2.0F, INITIAL_TOP + fall);
    plutovg_path_t *path = plutovg_path_clone(plutovg_canvas_get_path(t->canvas));
    plutovg_rect_t reach = {r.x, r.y, r.w, r.h};
    if (path != NULL) {
        (void)plutovg_path_extents(path, &reach, true);
    }
    // The picture reaches up into the accent
    const float over = fmaxf(0.0F, r.y - reach.y);
    r.y -= over;
    r.h += over;
    book_fill_image(t, book_cover_picture(), r, 1.0F);
    if (path != NULL) {
        plutovg_canvas_add_path(t->canvas, path);
        book_trace(t, 2.0F, d->foil);
        plutovg_path_destroy(path);
    }
    plutovg_canvas_restore(t->canvas);
}

/** The label below the title. */
static void paint_label(target *t, const design *d, book_rect r) {
    const label k = FRONTS[d->binding].label;
    const color ground = k == MASTHEAD || k == CLOTH ? d->ground : book_rgb(d->label, 1.0F);
    const color seam = k == CLOTH ? d->foil : book_rgb(d->label_ink, 0.5F);
    const float radius = k == PLATE ? d->q[5] : k == RULED ? 6.0F : 0.0F;
    if (k == NO_LABEL) {
        return;
    }
    if (k != MASTHEAD) {
        book_fill_shadow(t, (book_rect){r.x, r.y + 1.0F, r.w, r.h}, radius, 0.0F, k == PLATE || k == STRIP ? 2.0F : 3.0F,
                         book_dark(k == PLATE || k == STRIP ? 68 : 85));
    }
    book_fill_round(t, r, radius, ground);
    if (k == PLATE || k == CLOTH) {
        book_draw_frame(t, book_grown(r, -3.5F), fmaxf(0.0F, radius - 3.5F), 1.5F,
                        k == PLATE ? (line_style)(int)d->q[4] : LINE_DASHED, seam);
    } else if (k == RULED) {
        for (float y = r.y + 25.0F; y < r.y + r.h; y += 26.0F) {
            book_fill(t, (book_rect){r.x, y, r.w, fminf(1.0F, r.y + r.h - y)}, book_rgb(0x2B6CB0U, 34.0F / 255.0F));
        }
    } else if (k == TAG) {
        book_fill(t, (book_rect){r.x, r.y, r.w, 5.0F}, book_rgb(0xB3261EU, 1.0F));
    } else if (k == MASTHEAD) {
        book_fill(t, (book_rect){r.x, r.y, r.w, 4.0F}, d->foil);
        book_rule_line(t, r.x, r.y + r.h - 3.0F, r.w, 3.0F, LINE_DOUBLE, d->foil);
    }
}

/** The card that carries everything on marbled paper. */
static void paint_card(target *t, const design *d) {
    const bool small = t->h <= SMALL_FRONT;
    const book_rect r = small ? (book_rect){44.0F, 24.0F, t->w - 62.0F, t->h - 48.0F}
                              : (book_rect){56.0F, 38.0F, t->w - 84.0F, t->h - 76.0F};
    book_fill_shadow(t, (book_rect){r.x, r.y + 3.0F, r.w, r.h}, 0.0F, 0.0F, 8.0F, book_dark(85));
    book_fill(t, book_grown(r, 6.0F), d->soft);
    book_fill(t, book_grown(r, 5.0F), d->ground);
    book_fill(t, book_grown(r, 1.0F), d->foil);
    book_fill(t, r, d->ground);
}

void book_paint_words_and_picture(target *t, const design *d, const arrangement *a) {
    const front *f = &FRONTS[d->binding];
    if (d->binding == MARBLED) {
        paint_card(t, d);
    }
    if (d->binding == INITIAL) {
        paint_initial(t, d, a->title_y);
    } else {
        paint_picture(t, d, a->picture);
    }
    if (a->band > 0.0F) {
        const float y = a->title.y - (t->h <= SMALL_FRONT ? 12.0F : 18.0F);
        book_fill_shadow(t, (book_rect){-20.0F, y - 2.0F, t->w + 40.0F, a->band + 4.0F}, 0.0F, 0.0F, 5.0F, book_dark(85));
        book_fill(t, (book_rect){0.0F, y, t->w, a->band}, book_rgb(d->label, 1.0F));
    }
    if (a->text.h > 0.0F && (f->label == MASTHEAD || f->label == CLOTH)) {
        // The ground is as wide as the words
        const lettering words = book_text_lettering();
        const float wide = fminf(book_text_width(&words, d->text, strlen(d->text)), a->text.w);
        book_fill(t, (book_rect){a->text.x + (a->text.w - wide) / 2.0F - 7.0F, a->text.y - 7.0F, wide + 14.0F, a->text.h + 14.0F},
                  d->ground);
    }
    const lettering l = title_lettering(d, a->size);
    const float high = TITLE_LINE * a->size;
    if (f->size == UPRIGHT) {
        plutovg_canvas_save(t->canvas);
        book_turn(t, a->title.x, a->title.y + a->title.h, -90.0F);
        book_text_line(t, &l, high, d->title, a->title.h + 0.5F, a->title.x, a->title.y + a->title.h);
        book_pour(t, d->ink);
        plutovg_canvas_restore(t->canvas);
        return;
    }
    paint_label(t, d, a->title);
    (void)book_text_block(t, &l, high, d->title, (book_rect){a->title_x, a->title_y, a->title_w, 0.0F}, f->centered, a->title_lines);
    book_pour(t, f->label == CLOTH || f->label == MASTHEAD ? d->ink : book_rgb(d->label_ink, 1.0F));
}

book_rect book_close_area(const design *d, float w, float h) {
    if (h <= SMALL_FRONT) {
        return (book_rect){w - 36.0F, 6.0F, 30.0F, 30.0F};
    }
    if (d->binding == LINEN || d->binding == LEATHER || d->binding == ORNAMENTAL_FRAME) {
        return (book_rect){w - 57.0F, 17.0F, 40.0F, 40.0F};
    }
    return (book_rect){w - 48.0F, 10.0F, 40.0F, 40.0F};
}
