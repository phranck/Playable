/**
 * @file rules.c
 * @brief Identifier in, measures out. Nothing here may ever change, or books already on shelves would look different.
 */
#include "rules.h"
#include <math.h>
#include <string.h>

/** Groups of title fonts. */
typedef enum { SERIF, SANS, ROUND, MONO, SANS_OR_SERIF, MONO_OR_SANS } family;

/** The fonts of each group. */
static const struct {
    int count;
    book_asset fonts[13];
} FAMILIES[] = {
    [SERIF] = {7, {BOOK_ASSET_SOURCE_SERIF, BOOK_ASSET_GELASIO, BOOK_ASSET_BASKERVVILLE, BOOK_ASSET_VOLLKORN,
                   BOOK_ASSET_GARAMOND, BOOK_ASSET_LORA, BOOK_ASSET_PLAYFAIR}},
    [SANS] = {6, {BOOK_ASSET_INTER, BOOK_ASSET_FIGTREE, BOOK_ASSET_JOST, BOOK_ASSET_CABIN, BOOK_ASSET_YSABEAU,
                  BOOK_ASSET_ARIMO}},
    [ROUND] = {3, {BOOK_ASSET_NUNITO, BOOK_ASSET_FIGTREE, BOOK_ASSET_ROUNDED}},
    [MONO] = {3, {BOOK_ASSET_JETBRAINS_MONO, BOOK_ASSET_BITTER, BOOK_ASSET_COURIER_PRIME}},
    [SANS_OR_SERIF] = {13, {BOOK_ASSET_INTER, BOOK_ASSET_FIGTREE, BOOK_ASSET_JOST, BOOK_ASSET_CABIN, BOOK_ASSET_YSABEAU,
                            BOOK_ASSET_ARIMO, BOOK_ASSET_SOURCE_SERIF, BOOK_ASSET_GELASIO, BOOK_ASSET_BASKERVVILLE,
                            BOOK_ASSET_VOLLKORN, BOOK_ASSET_GARAMOND, BOOK_ASSET_LORA, BOOK_ASSET_PLAYFAIR}},
    [MONO_OR_SANS] = {9, {BOOK_ASSET_JETBRAINS_MONO, BOOK_ASSET_BITTER, BOOK_ASSET_COURIER_PRIME, BOOK_ASSET_INTER,
                          BOOK_ASSET_FIGTREE, BOOK_ASSET_JOST, BOOK_ASSET_CABIN, BOOK_ASSET_YSABEAU, BOOK_ASSET_ARIMO}},
};

/** Values from low to high in fixed steps. A choice from n possibilities is the range from 0 to n - 1. */
typedef struct {
    float low, high, step;
} span;

/** A choice from n possibilities. */
#define CHOICE(n) {0.0F, (float)((n) - 1), 1.0F}

/** Rules of one binding. */
typedef struct {
    family fonts;
    float lower;      /**< How much lower than usual the title starts, in points. */
    span q[5];        /**< Its measures; what they mean is said where they are drawn. */
} rule;

static const rule RULES[BOOK_BINDINGS + 1] = {
    [LINEN] = {SERIF, 0.0F, {{6, 16, 1}, {3, 9, 1}, CHOICE(4), {1, 3, 0.5F}, {0, 16, 4}}},
    [HALF_LINEN] = {SANS, 0.0F, {{24, 50, 2}, {10, 46, 4}, {2, 22, 2}, {14, 64, 2}}},
    [LEATHER] = {SERIF, 16.0F, {{42, 88, 2}, CHOICE(2), {4, 9, 1}, CHOICE(4), CHOICE(4)}},
    [TITLE_PLATE] = {SERIF, 0.0F, {CHOICE(7), {0, 0, 0}, {8, 20, 2}, CHOICE(4), {0, 10, 2}}},
    [COLOR_FIELDS] = {SANS, 0.0F, {{38, 86, 4}, {0, 26, 2}, {8, 30, 2}, {168, 192, 4}, {24, 46, 2}}},
    [PAPER_BAND] = {ROUND, 0.0F, {{54, 84, 2}, CHOICE(7), {4, 14, 1}, {1, 6, 1}, CHOICE(4)}},
    [CIRCLES] = {SANS, 0.0F, {{0, 100, 5}, {30, 95, 5}, {46, 116, 5}, {70, 160, 10}, CHOICE(5)}},
    [STRIPES] = {SANS, 0.0F, {CHOICE(8), {3, 18, 1}, {6, 26, 2}, {0, 3, 1}}},
    [MARBLED] = {SERIF, 0.0F, {{0, 100, 5}, {0, 100, 5}, {260, 620, 20}, CHOICE(2)}},
    [WRAPAROUND] = {SANS, 0.0F, {{0, 100, 10}, {50, 92, 3}, {0.24F, 0.44F, 0.02F}, {10, 46, 4}}},
    [ORNAMENTAL_FRAME] = {SERIF, 10.0F, {{6, 11, 1}, CHOICE(6), {1, 3, 1}, {6, 15, 1}, CHOICE(4)}},
    [NOTEBOOK] = {MONO, 0.0F, {{26, 60, 2}, {6, 12, 1}, CHOICE(5), {8, 15, 1}, {1, 5, 1}}},
    [INITIAL] = {SANS_OR_SERIF, 0.0F, {{180, 340, 10}, {30, 120, 6}, {0.1F, 0.22F, 0.02F}, {-16, 16, 2}}},
    [DOTS] = {ROUND, 0.0F, {{10, 30, 2}, {0.12F, 0.32F, 0.02F}, CHOICE(2), {0.4F, 1, 0.2F}}},
    [VOICE] = {SANS, 0.0F, {{0.16F, 0.36F, 0.02F}, {0.7F, 1.15F, 0.05F}}},
    [LEATHER_CORNERS] = {SERIF, 24.0F, {{20, 40, 2}, {26, 50, 2}, {16, 36, 4}, {0, 5, 1}}},
    [WAVES] = {SANS, 0.0F, {{16, 44, 2}, {0.4F, 0.62F, 0.02F}}},
    [CHECKS] = {ROUND, 0.0F, {{5, 18, 1}, {5, 18, 1}, CHOICE(4), {0, 2, 1}}},
    [RAYS] = {SANS, 0.0F, {{15, 85, 5}, CHOICE(7), {90, 210, 10}, {14, 40, 2}}},
    [PINSTRIPES] = {SERIF, 0.0F, {{2, 12, 1}, {2, 8, 1}, {1, 4, 1}, {4, 14, 1}}},
    [FILM_STRIP] = {.fonts = SANS, .lower = 4.0F},
    [STAVES] = {.fonts = SERIF},
    [BLUEPRINT] = {.fonts = MONO_OR_SANS},
    [CONTOURS] = {.fonts = SANS},
    [STAR_CHART] = {.fonts = SERIF},
    [NEWSPAPER] = {.fonts = SERIF, .lower = 14.0F},
    [CIRCUIT] = {.fonts = MONO},
    [HERRINGBONE] = {.fonts = SERIF},
    [ART_DECO] = {.fonts = SERIF, .lower = 34.0F},
    [TRIANGLES] = {.fonts = SANS},
    [PIXELS] = {.fonts = MONO},
    [PLAYING_FIELD] = {.fonts = SANS},
    [RACING_STRIPES] = {.fonts = SANS, .lower = 26.0F},
    [VINES] = {.fonts = SERIF},
    [TILES] = {.fonts = SANS},
    [THREAD_SEWN] = {SERIF, 8.0F, {CHOICE(7)}},
    [HALFTONE] = {.fonts = ROUND},
    [MOUNTAINS] = {.fonts = SANS},
    [FILE_FOLDER] = {MONO, 22.0F, {CHOICE(7)}},
    [SKYLINE] = {.fonts = SANS},
    [AIRMAIL] = {.fonts = MONO, .lower = 12.0F},
    [CONFETTI] = {.fonts = ROUND},
};

/** Continues a hash over the characters of a string. */
static uint32_t hash_on(uint32_t h, const char *s) {
    const size_t length = strlen(s);
    for (size_t at = 0U; at < length;) {
        h = (h ^ (uint32_t)book_next_char(s, length, &at)) * 16777619U;
    }
    return h;
}

uint32_t book_number(const char *id, const char *name) {
    uint32_t h = hash_on(hash_on(hash_on(2166136261U, "playable-3135-"), id), name);
    h ^= h >> 15U;
    h *= 2246822519U;
    return h ^ (h >> 13U);
}

/** A value of a range for a property. */
static float choose(const char *id, const char *name, span s) {
    const uint32_t n = s.step > 0.0F ? (uint32_t)lroundf((s.high - s.low) / s.step) + 1U : 1U;
    return s.low + (float)(book_number(id, name) % n) * s.step;
}

int book_binding(const char *id) { return id != NULL ? (int)(book_number(id, "") % BOOK_BINDINGS) + 1 : 0; }

int book_width(const char *id) {
    return BOOK_NARROWEST + (id != NULL ? (int)(book_number(id, "-width") % (uint32_t)(BOOK_WIDEST - BOOK_NARROWEST + 1)) : 0);
}

int book_binding_of(const book_info *book) {
    return book->binding >= 1 && book->binding <= BOOK_BINDINGS ? book->binding : book_binding(book->id);
}

/** One of so many books is light without a light cover. */
#define LIGHT_ONE_IN 7U

bool book_prefers_light(const char *id) { return id != NULL && book_number(id, "-light") % LIGHT_ONE_IN == 0U; }

/** One of two books of a suitable binding prints its cover over the whole front. */
#define PRINTED_ONE_IN 2U

book_print book_print_of(const book_info *book) {
    switch (book_binding_of(book)) {
    case LINEN: case LEATHER: case MARBLED: case ORNAMENTAL_FRAME: case NOTEBOOK: case INITIAL: case LEATHER_CORNERS:
    case FILM_STRIP: case BLUEPRINT: case NEWSPAPER: case VINES: case FILE_FOLDER: case AIRMAIL:
        // Frames, leather, stamps and tapes are what these books are recognized by
        return BOOK_PRINT_NONE;
    default:
        break;
    }
    if (book_number(book->id, "-printed") % PRINTED_ONE_IN != 0U) {
        return BOOK_PRINT_NONE;
    }
    switch (book_binding_of(book)) {
    case TITLE_PLATE: case PAPER_BAND: case HERRINGBONE: case THREAD_SEWN:
        return BOOK_PRINT_BANDED;
    case DOTS: case HALFTONE:
        return BOOK_PRINT_TONED;
    case WRAPAROUND: case MOUNTAINS:
        return BOOK_PRINT_FADING;
    default:
        return (book_print)(BOOK_PRINT_FADING + (int)(book_number(book->id, "-print-kind") % 3U));
    }
}

bool book_print_covers_fold(const book_info *book) {
    const book_print print = book_print_of(book);
    if (print == BOOK_PRINT_NONE || book_binding_of(book) == HALF_LINEN) {
        return false;
    }
    // One color on cloth is printed in a single pass, over everything
    return print == BOOK_PRINT_TONED || book_number(book->id, "-print-fold") % 2U == 0U;
}

/** Finds the colors of labels and paper bands. */
static void choose_label(design *d) {
    static const uint32_t papers[] = {0xF6F1E4U, 0xFFFFFFU, 0xE4D2AEU, 0xFFE887U, 0xD8E6EEU, 0xF4D9D4U, 0xDFE8D2U};
    static const uint32_t plates[][2] = {{0xF4ECD8U, 0x2B2118U}, {0xFFFFFFU, 0x1D1D1FU}, {0x7A1F1CU, 0xF3DCA4U},
                                         {0x1F3D2FU, 0xF0DFAEU}, {0x1D2A44U, 0xF2E2B6U}, {0x221D1AU, 0xE9CF97U},
                                         {0xE4D2AEU, 0x3A2413U}};
    d->label = d->info->color;
    d->label_ink = d->info->ink;
    if (d->binding == TITLE_PLATE) {
        d->label = plates[(int)d->q[1]][0];
        d->label_ink = plates[(int)d->q[1]][1];
    } else if (d->binding == PAPER_BAND) {
        d->label = papers[(int)d->q[2]];
        d->label_ink = 0x2B2118U;
    } else if (d->binding == THREAD_SEWN || d->binding == FILE_FOLDER) {
        d->label = papers[(int)d->q[1]];
        d->label_ink = d->binding == THREAD_SEWN ? 0x2B2118U : 0x22252AU;
    } else if (d->binding == NOTEBOOK) {
        d->label = 0xFDFCF7U;
        d->label_ink = 0x22252AU;
    }
}

/** From this strength of its weakest channel and from this luminance on a ground is light. */
#define PALE_CHANNEL 0.62F
#define PALE_LUMINANCE 0.58F

/** Lightness of the tone the patterns of a light book are printed in. */
#define PALE_TONE 0.42F

/**
 * Gives a light book patterns in a deep tone of its own color. In the color of its lettering, which is almost black, they
 * would look like dirt on it.
 */
static void choose_pale_tones(design *d) {
    const float g[] = {d->ground.r, d->ground.g, d->ground.b};
    const float least = fminf(g[0], fminf(g[1], g[2]));
    const float most = fmaxf(g[0], fmaxf(g[1], g[2]));
    // Squares instead of a power curve, close enough to tell light from middling
    const float light = 0.2126F * g[0] * g[0] + 0.7152F * g[1] * g[1] + 0.0722F * g[2] * g[2];
    d->pale = least >= PALE_CHANNEL && light >= PALE_LUMINANCE;
    if (!d->pale) {
        return;
    }
    float deep[3];
    for (int i = 0; i < 3; i++) {
        const float k = g[i] / most;
        deep[i] = PALE_TONE * k * k * k * k * k * k;
    }
    const color tone = {deep[0], deep[1], deep[2], 1.0F};
    d->faint = book_faded(tone, 0.12F);
    d->soft = book_faded(tone, 0.27F);
    d->foil = book_faded(tone, 0.85F);
}

design book_describe(const book_info *book) {
    static const char *const names[] = {"", "-q1", "-q2", "-q3", "-q4", "-q5"};
    design d;
    memset(&d, 0, sizeof d);
    d.info = book;
    d.binding = book_binding_of(book);
    d.print = book_print_of(book);
    const rule *r = &RULES[d.binding];
    d.face = FAMILIES[r->fonts].fonts[book_number(book->id, "-schrift") % (uint32_t)FAMILIES[r->fonts].count];
    d.size = choose(book->id, "-groesse", (span){17.0F, 22.0F, 0.5F});
    d.spacing = choose(book->id, "-laufweite", (span){-0.4F, 0.9F, 0.1F});
    d.title_top = choose(book->id, "-titel", (span){18.0F, 40.0F, 2.0F}) + r->lower;
    d.grain = (material)(book_number(book->id, "-material") % 5U);
    for (int i = 1; i <= 5; i++) {
        d.q[i] = choose(book->id, names[i], r->q[i - 1]);
    }
    if (d.binding == NOTEBOOK) {
        d.spacing = -0.8F;
    }
    if (book_is_italic(&d)) {
        d.face = BOOK_ASSET_ITALIC;
    }
    d.ground = book_rgb(book->color, 1.0F);
    d.ink = book_rgb(book->ink, 1.0F);
    d.faint = book_rgb(book->ink, 0.09F);
    d.soft = book_rgb(book->ink, 0.20F);
    d.foil = book_rgb(book->ink, 0.72F);
    choose_pale_tones(&d);
    choose_label(&d);
    return d;
}

bool book_is_on_paper(const design *d) { return d->binding == PAPER_BAND && !d->info->contents; }

bool book_is_italic(const design *d) { return d->binding == MARBLED && d->q[4] < 0.5F; }

bool book_reads_up(const book_info *book) { return !book->english && book_number(book->id, "-richtung") % 5U < 2U; }
