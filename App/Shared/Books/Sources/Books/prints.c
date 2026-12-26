/**
 * @file prints.c
 * @brief Covers printed over the whole front, and what keeps the words on them legible.
 */
#include "bindings.h"
#include <math.h>

/** How much of the book's color lies over the cover behind the words. */
#define VEIL 0.96F
/** Least contrast of the lettering on the veil. Grain and light lie above it and take a little away again. */
#define VEIL_CONTRAST 5.4F
/** Heights above the title on a front of 560 points: where the veil begins and where it is complete. */
#define VEIL_ABOVE 120.0F
#define VEIL_FULL 12.0F
#define VEIL_FRONT 560.0F
/** Room above the title on a band, on usual and on small fronts, and the distance of the line from its edge. */
#define BAND_ABOVE 22.0F
#define BAND_ABOVE_SMALL 12.0F
#define BAND_LINE 5.0F
/** Room between the dot behind the cross and the area that answers to it. */
#define CLOSE_MARGIN 9.0F

/** Light of a channel from 0 to 1. A polynomial instead of a power, because that is the same on every system. */
static float light_of(float c) { return c * (c * (c * 0.305306011F + 0.682171111F) + 0.012522878F); }

/** Luminance of a color. */
static float luminance(color c) { return 0.2126F * light_of(c.r) + 0.7152F * light_of(c.g) + 0.0722F * light_of(c.b); }

/** True when the lettering is lighter than the book. */
static bool is_dark(const design *d) { return luminance(d->ink) > luminance(d->ground); }

/**
 * Color of the veil: that of the book, moved away from the lettering until the lettering is legible even where the cover
 * below is as light or as dark as the lettering itself.
 */
static color veil_color(const design *d, float alpha) {
    const bool dark = is_dark(d);
    const color end = book_rgb(dark ? 0U : 0xFFFFFFU, 1.0F);
    const color worst = book_rgb(dark ? 0xFFFFFFU : 0U, 1.0F);
    const float ink = luminance(d->ink) + 0.05F;
    color veil = d->ground;
    for (int i = 0; i < 40; i++) {
        const float seen = luminance(book_mixed(veil, worst, alpha)) + 0.05F;
        if ((dark ? ink / seen : seen / ink) >= VEIL_CONTRAST) {
            break;
        }
        veil = book_mixed(end, veil, 0.04F);
    }
    return veil;
}

/**
 * Places a cover over the front from a left edge on. Through the fold it lies a little further right than the front, so that
 * hardly anything is cut off at the outer edge and nothing important lies in the fold.
 * @param height What has to be covered.
 * @param cut    Share of the surplus height that disappears at the top instead of below the words.
 */
static book_rect cover_area(const target *t, float left, float height, float cut) {
    const float ratio = book_picture_ratio(book_cover_picture());
    const float middle = (left + t->w + (left < FOLD ? FOLD / 4.0F : 0.0F)) / 2.0F;
    const float w = fmaxf(2.0F * (middle - left), height / ratio);
    return (book_rect){middle - w / 2.0F, cut * (height - w * ratio), w, w * ratio};
}

/** Places tried for the cut of a banded cover, and what a cut away from the middle costs in unrest. */
#define CUTS 16
#define CUT_COST 0.03F

/**
 * Finds out how much of a cover disappears above a band instead of behind it. A band cuts sharply, so it looks for quiet rows
 * and leaves lettering whole where it can.
 */
static float quiet_cut(const target *t, float left, float height) {
    const picture *cover = book_cover_picture();
    float best = 0.5F;
    float least = 2.0F;
    for (int i = 0; i <= CUTS; i++) {
        const float cut = (float)i / (float)CUTS;
        const book_rect r = cover_area(t, left, height, cut);
        const float unrest = book_picture_unrest(cover, -r.y / r.h) + book_picture_unrest(cover, (height - r.y) / r.h) +
                             CUT_COST * fabsf(cut - 0.5F);
        if (unrest < least) {
            least = unrest;
            best = cut;
        }
    }
    return best;
}

/** Prints the cover from a left edge on. */
static void print_cover(target *t, const design *d, book_rect r, float left, fade across, fade down) {
    plutovg_canvas_save(t->canvas);
    // Hidden columns are clear, so that a cover that begins behind the fold ends exactly there
    const fade shown = across.clear > across.full ? across : (fade){left - 0.01F, left};
    if (d->print == BOOK_PRINT_TONED) {
        const bool dark = is_dark(d);
        const color deep = dark ? book_mixed(book_rgb(0U, 1.0F), d->ground, 0.55F) : book_mixed(d->ink, d->ground, 0.72F);
        const color pale = dark ? book_mixed(book_rgb(0xFFFFFFU, 1.0F), d->ground, 0.78F) : book_mixed(book_rgb(0xFFFFFFU, 1.0F), d->ground, 0.35F);
        book_tone_image(t, book_cover_picture(), r, 1.0F, shown, down, deep, pale);
    } else {
        book_blend_image(t, book_cover_picture(), r, 1.0F, shown, down);
    }
    plutovg_canvas_restore(t->canvas);
}

/** Cloth on the fold, with the edge of the printed paper beside it. */
static void paint_cloth(target *t, float edge) {
    const stop shade[] = {{0.0F, book_dark(70)}, {4.0F, book_dark(0)}};
    book_paint_linen(t, (book_rect){0.0F, 0.0F, edge, t->h});
    book_ramp(t, (book_rect){edge, 0.0F, 4.0F, t->h}, 90.0F, shade, COUNT(shade));
}

/** A band around the foot of the book, of cloth or of paper. */
static void paint_band(target *t, const design *d, float top) {
    const bool paper = book_is_on_paper(d);
    const book_rect r = {0.0F, top, t->w, t->h - top};
    book_fill_shadow(t, (book_rect){-20.0F, top - 1.0F, t->w + 40.0F, r.h + 20.0F}, 0.0F, 0.0F, 6.0F, book_dark(110));
    book_fill(t, r, paper ? book_rgb(d->label, 1.0F) : d->ground);
    if (paper) {
        book_fill(t, (book_rect){0.0F, top, t->w, 1.0F}, book_light(200));
        return;
    }
    book_paint_linen(t, r);
    book_fill(t, (book_rect){0.0F, top + BAND_LINE, t->w, 1.5F}, d->foil);
}

/** Cover beside the words of a compact head. */
static void paint_head_print(target *t, const design *d, const arrangement *a, float left) {
    const book_rect r = a->picture;
    book_fill_shadow(t, (book_rect){a->title.x, a->title.y, a->title.w, a->text.y + a->text.h - a->title.y}, 12.0F, 0.0F, 10.0F,
                     book_faded(d->ground, 0.7F));
    const fade across = {r.x + r.w, r.x + 0.68F * r.w};
    const fade down = {r.y + r.h, r.y + 0.8F * r.h};
    print_cover(t, d, r, left, across, down);
}

void book_paint_print(target *t, const design *d, const arrangement *a) {
    const bool through = book_print_covers_fold(d->info);
    const float left = through ? 0.0F : d->binding == HALF_LINEN ? fmaxf(d->q[1], FOLD) : FOLD;
    if (d->info->contents) {
        paint_head_print(t, d, a, left);
        return;
    }
    const float band = a->title.y - (t->h <= SMALL_FRONT ? BAND_ABOVE_SMALL : BAND_ABOVE);
    const float full = a->title.y - VEIL_FULL;
    const bool banded = d->print == BOOK_PRINT_BANDED;
    const book_rect r = cover_area(t, left, banded ? band : full, banded ? quiet_cut(t, left, band) : 0.0F);
    const fade whole = {-2.0F, -1.0F};
    print_cover(t, d, r, left, whole, whole);
    if (d->binding == HALF_LINEN) {
        book_paint_ground(t, d, true);
    } else if (!through) {
        paint_cloth(t, left);
    }
    if (banded) {
        paint_band(t, d, band);
    } else {
        const color veil = veil_color(d, VEIL);
        const float start = fmaxf(0.0F, full - VEIL_ABOVE * fminf(1.0F, t->h / VEIL_FRONT));
        const float end = fmaxf(full, fminf(t->h, r.y + r.h) - 2.0F);
        const stop fall[] = {{start, book_faded(veil, 0.0F)}, {start + 0.35F * (full - start), book_faded(veil, 0.2F)},
                             {start + 0.7F * (full - start), book_faded(veil, 0.66F)}, {full, book_faded(veil, VEIL)},
                             {end, veil}};
        book_ramp(t, (book_rect){left, 0.0F, t->w - left, t->h}, 180.0F, fall, COUNT(fall));
    }
    // A printed dot in the color of the book keeps the cross legible on any cover
    const book_rect close = book_close_area(d, t->w, t->h);
    const float dot = fminf(close.w, close.h) - 2.0F * CLOSE_MARGIN;
    book_fill_round(t, (book_rect){close.x + (close.w - dot) / 2.0F, close.y + (close.h - dot) / 2.0F, dot, dot}, dot / 2.0F,
                    book_faded(veil_color(d, VEIL), VEIL));
}
