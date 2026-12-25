/**
 * @file grounds.c
 * @brief Materials and decoration of the bindings 1 to 20.
 */
#include "bindings.h"
#include "exact.h"
#include <math.h>
#include <string.h>

color tone_color(const design *d, tone k) {
    switch (k) {
    case GROUND:
        return d->ground;
    case FAINT:
        return d->faint;
    case SOFT:
        return d->soft;
    case FOIL:
        return d->foil;
    case INK:
        return d->ink;
    case WHITE:
        return light(255);
    case BLACK:
        return dark(187);
    default:
        return dark(0);
    }
}

/** Threads of one point, a dark, a light and a free one. */
static void threads(target *t, book_rect r, float degrees, int shade, int shine, float period) {
    gradient g = {.count = 0, .repeats = true};
    add_stop(&g, 0.0F, dark(shade));
    add_stop(&g, 1.0F, dark(shade));
    add_stop(&g, 1.0F, light(shine));
    add_stop(&g, 2.0F, light(shine));
    if (period > 2.0F) {
        add_stop(&g, 2.0F, dark(0));
        add_stop(&g, period, dark(0));
    }
    fill_linear(t, r, degrees, &g);
}

void paint_linen(target *t, book_rect r) {
    threads(t, r, 90.0F, 23, 18, 3.0F);
    threads(t, r, 0.0F, 28, 20, 3.0F);
}

/** Dots of one color in the middle of tiles, solid up to a radius and gone at another. */
static void dots(target *t, tile k, float solid, float gone, color c) {
    gradient g = {.count = 0, .repeats = false};
    add_stop(&g, solid, c);
    add_stop(&g, gone, faded(c, 0.0F));
    fill_tiles(t, whole(t), &k, &g);
}

void paint_grain(target *t, material m) {
    if (m == WOVEN) {
        threads(t, whole(t), 90.0F, 11, 11, 2.0F);
        threads(t, whole(t), 0.0F, 11, 11, 2.0F);
    } else if (m == RIBBED) {
        threads(t, whole(t), 0.0F, 10, 13, 3.0F);
    } else if (m == GRAINED) {
        dots(t, (tile){2.0F, 3.0F, 7.0F, 5.0F, 0.5F, false}, 0.8F, 1.4F, light(31));
        dots(t, (tile){0.0F, 0.0F, 5.0F, 7.0F, 0.5F, false}, 0.8F, 1.4F, dark(31));
    }
}

/** Fills a strip across the whole width. */
static void across(target *t, float y, float height, color c) { fill(t, (book_rect){0.0F, y, t->w, height}, c); }

/** 1: linen with a printed border. */
static void linen(target *t, const design *d, bool front) {
    paint_linen(t, whole(t));
    const line_style style = (line_style)(int)d->q[3];
    if (front) {
        frame(t, (book_rect){40.0F, 13.0F, t->w - 53.0F, t->h - 26.0F}, d->q[5], d->q[4], style, d->soft);
        return;
    }
    const float ys[] = {d->q[1], d->q[1] + 1.0F + d->q[2], t->h - d->q[1] - 1.0F, t->h - d->q[1] - 2.0F - d->q[2]};
    for (int i = 0; i < COUNT(ys); i++) {
        rule_line(t, 0.0F, ys[i], t->w, 1.0F, style, d->foil);
    }
}

/** 2: a back of linen, on the front as a strip along the fold. */
static void half_linen(target *t, const design *d, bool front) {
    const color back = rgb(0U, d->q[2] / 100.0F);
    if (front) {
        const float w = fmaxf(d->q[1], FOLD);
        const stop shade[] = {{0.0F, dark(68)}, {4.0F, dark(0)}};
        fill(t, (book_rect){0.0F, 0.0F, w, t->h}, back);
        paint_linen(t, (book_rect){0.0F, 0.0F, w, t->h});
        fill(t, (book_rect){w, 0.0F, 5.0F, t->h}, d->soft);
        ramp(t, (book_rect){w, 0.0F, 4.0F, t->h}, 90.0F, shade, COUNT(shade));
        fill(t, (book_rect){w, 0.0F, 1.0F, t->h}, light(56));
        return;
    }
    across(t, 0.0F, t->h, back);
    across(t, d->q[4], 1.0F, d->foil);
    across(t, d->q[4] + 1.0F, d->q[3], d->soft);
    across(t, d->q[4] + 1.0F + d->q[3], 1.0F, d->foil);
    paint_linen(t, whole(t));
}

/** 3: leather, with raised bands on the spine and a tooled frame on the front. */
static void leather(target *t, const design *d, bool front) {
    if (front) {
        static const line_style styles[] = {LINE_DOUBLE, LINE_SOLID, LINE_RIDGE, LINE_DOTTED};
        dots(t, (tile){2.0F, 3.0F, 7.0F, d->q[3], 0.5F, false}, 1.0F, 1.6F, light(23));
        dots(t, (tile){0.0F, 0.0F, d->q[3], 6.0F, 0.5F, false}, 1.0F, 1.6F, dark(23));
        frame(t, (book_rect){40.0F, 13.0F, t->w - 53.0F, t->h - 26.0F}, 0.0F, 4.0F, styles[(int)d->q[4]],
              faded(d->foil, 0.72F * 0.7F));
        return;
    }
    const float ys[] = {t->h - 79.0F - d->q[1], t->h - 79.0F, t->h - 21.0F, 9.0F + d->q[2] * 15.0F, 9.0F};
    const stop s[] = {{0.0F, dark(0)},   {1.0F, dark(77)},   {4.0F, light(89)},
                      {7.0F, light(26)}, {11.0F, dark(102)}, {13.0F, dark(0)}};
    for (int i = 0; i < COUNT(ys); i++) {
        ramp(t, (book_rect){0.0F, ys[i], t->w, 13.0F}, 180.0F, s, COUNT(s));
    }
}

/** 4: linen; the plate comes with the title. */
static void title_plate(target *t, const design *d, bool front) {
    (void)d;
    (void)front;
    paint_linen(t, whole(t));
}

/** 5: broad slanted fields. */
static void color_fields(target *t, const design *d, bool front) {
    (void)front;
    const float end = linear_length(whole(t), d->q[4]);
    const color middle = faded(d->ink, d->q[3] / 100.0F);
    const color strong = faded(d->ink, d->q[5] / 100.0F);
    gradient g = {.count = 0, .repeats = false};
    add_stripe(&g, -1.0F, d->q[2], strong);
    add_stop(&g, end - 3.0F * d->q[1] - 0.2F, faded(d->ink, 0.0F));
    add_stop(&g, end - 3.0F * d->q[1] + 0.2F, d->faint);
    add_stop(&g, end - 2.0F * d->q[1] - 0.2F, d->faint);
    add_stop(&g, end - 2.0F * d->q[1] + 0.2F, middle);
    add_stop(&g, end - d->q[1] - 0.2F, middle);
    add_stop(&g, end - d->q[1] + 0.2F, strong);
    fill_linear(t, whole(t), d->q[4], &g);
}

/** 6: a paper band at the foot of the spine. The one of the front grows with its words. */
static void paper_band(target *t, const design *d, bool front) {
    if (front) {
        return;
    }
    const float top = t->h - d->q[1];
    fill_shadow(t, (book_rect){-20.0F, top - 1.0F, t->w + 40.0F, d->q[1] + 20.0F}, 0.0F, 0.0F, 3.0F, dark(85));
    across(t, top, d->q[1], rgb(d->label, 1.0F));
    across(t, top, 1.0F, light(255));
    rule_line(t, 0.0F, top + d->q[3], t->w, d->q[4], (line_style)(int)d->q[5], faded(d->ground, 0.6F));
}

/** A disc with a hole. */
static void disc(target *t, float x, float y, float radius, float hole, color c) {
    plutovg_canvas_circle(t->canvas, x, y, radius);
    if (hole > 0.0F) {
        plutovg_canvas_circle(t->canvas, x, y, hole);
    }
    plutovg_canvas_set_fill_rule(t->canvas, PLUTOVG_FILL_RULE_EVEN_ODD);
    pour(t, c);
    plutovg_canvas_set_fill_rule(t->canvas, PLUTOVG_FILL_RULE_NON_ZERO);
}

/** 7: circles and rings. */
static void circles(target *t, const design *d, bool front) {
    static const float holes[] = {0.0F, 0.0F, 0.5F, 0.62F, 0.76F};
    (void)front;
    const float hole = holes[(int)d->q[5]];
    const float x = t->w * d->q[1] / 100.0F;
    const float y = t->h * d->q[2] / 100.0F;
    disc(t, x, t->h * 0.04F, d->q[3] * 0.7F, 0.0F, d->faint);
    disc(t, t->w - x, y * 0.55F, d->q[4] * 0.7F, d->q[4] * 0.7F * hole, d->faint);
    disc(t, t->w - x, t->h, d->q[4], 0.0F, d->faint);
    disc(t, x, y, d->q[3], d->q[3] * hole, d->soft);
}

/** Repeated broad faint stripes with a narrow stronger one in between. */
static void bars(target *t, const design *d, float degrees, float broad, float from, float to, float period) {
    const float quarter = degrees / 90.0F;
    const float edge = fabsf(quarter - roundf(quarter)) < 1e-4F ? 0.0F : 0.4F;
    const color none = faded(d->ink, 0.0F);
    gradient g = {.count = 0, .repeats = true};
    add_stop(&g, 0.0F, d->faint);
    add_stop(&g, broad, d->faint);
    add_stop(&g, broad + edge, none);
    if (to > from) {
        add_stop(&g, from, none);
        add_stop(&g, from + edge, d->soft);
        add_stop(&g, to, d->soft);
        add_stop(&g, to + edge, none);
    }
    add_stop(&g, period - edge, none);
    add_stop(&g, period, edge > 0.0F ? d->faint : none);
    fill_linear(t, whole(t), degrees, &g);
}

/** 8: slanted stripes. */
static void stripes(target *t, const design *d, bool front) {
    static const float angles[] = {20.0F, 32.0F, 45.0F, 58.0F, 122.0F, 135.0F, 148.0F, 160.0F};
    (void)front;
    const float from = d->q[2] + d->q[3] * 0.5F;
    bars(t, d, angles[(int)d->q[1]], d->q[2], from, from + d->q[4], d->q[2] + d->q[3] + d->q[4]);
}

/** 9: marbled paper, on the front with a linen fold. */
static void marbled(target *t, const design *d, bool front) {
    const picture *marble = asset_picture(BOOK_ASSET_MARBLE);
    const float w = d->q[3];
    const float h = w * picture_ratio(marble);
    fill_texture(t, marble, whole(t), (book_rect){(t->w - w) * d->q[1] / 100.0F, (t->h - h) * d->q[2] / 100.0F, w, h});
    if (front) {
        const stop shade[] = {{0.0F, dark(70)}, {4.0F, dark(0)}};
        ramp(t, (book_rect){FOLD, 0.0F, 4.0F, t->h}, 90.0F, shade, COUNT(shade));
        fill(t, (book_rect){0.0F, 0.0F, FOLD, t->h}, d->ground);
        paint_linen(t, (book_rect){0.0F, 0.0F, FOLD, t->h});
    }
}

/** 10: a part of the cover runs around the spine. On the front the picture itself takes its place. */
static void wraparound(target *t, const design *d, bool front) {
    if (!front) {
        const float h = t->h * d->q[2] / 100.0F;
        const float w = h / picture_ratio(cover_picture());
        place_image(t, cover_picture(), (book_rect){(t->w - w) * d->q[1] / 100.0F, t->h - h, w, h}, d->q[3],
                    t->h * d->q[4] / 100.0F, t->h * 0.8F);
    }
}

/** One ornament of the border on the spine, inside a square. */
static void ornament(plutovg_canvas_t *c, int kind, float x, float y, float s) {
    const float m = x + s / 2.0F;
    if (kind == 0) {
        for (int side = 0; side < 2; side++) {
            const float far = x + (float)side * s;
            plutovg_canvas_move_to(c, m, y + s / 2.0F);
            plutovg_canvas_line_to(c, far, y);
            plutovg_canvas_line_to(c, far, y + s);
            plutovg_canvas_close_path(c);
        }
    } else if (kind == 1 || kind == 3) {
        plutovg_canvas_circle(c, m, y + s / 2.0F, s * (kind == 1 ? 0.2475F : 0.361F));
        if (kind == 3) {
            plutovg_canvas_circle(c, m, y + s / 2.0F, s * 0.219F);
        }
    } else if (kind == 2) {
        plutovg_canvas_move_to(c, m, y);
        plutovg_canvas_line_to(c, x + s, y + s * 0.866F);
        plutovg_canvas_line_to(c, x + s, y + s);
        plutovg_canvas_line_to(c, x, y + s);
        plutovg_canvas_line_to(c, x, y + s * 0.866F);
        plutovg_canvas_close_path(c);
    } else if (kind == 4) {
        plutovg_canvas_rect(c, x, y, s * 0.45F, s);
    } else {
        plutovg_canvas_circle(c, m, y + s, s * 0.66F);
        plutovg_canvas_circle(c, m, y + s, s * 0.414F);
    }
}

/** 11: a border of ornaments on the spine, a frame with corners on the front. */
static void ornamental_frame(target *t, const design *d, bool front) {
    if (front) {
        const float s = d->q[4];
        const book_rect r = {38.0F, 12.0F, t->w - 50.0F, t->h - 24.0F};
        frame(t, r, 0.0F, 1.0F, LINE_SOLID, d->foil);
        frame(t, grown(r, d->q[3] - 8.0F), 0.0F, d->q[3], (line_style)(int)d->q[5], d->foil);
        for (int i = 0; i < 4; i++) {
            fill(t, (book_rect){i % 2 == 0 ? FOLD : t->w - 7.0F - s, i < 2 ? 7.0F : t->h - 7.0F - s, s, s}, d->foil);
        }
        return;
    }
    const float s = d->q[1];
    const float middle = (t->w - s) / 2.0F;
    plutovg_canvas_set_fill_rule(t->canvas, PLUTOVG_FILL_RULE_EVEN_ODD);
    for (float x = middle - ceilf(middle / s) * s; x < t->w; x += s) {
        plutovg_canvas_save(t->canvas);
        plutovg_canvas_clip_rect(t->canvas, x, 7.0F, s, s);
        ornament(t->canvas, (int)d->q[2], x, 7.0F, s);
        pour(t, d->foil);
        plutovg_canvas_restore(t->canvas);
    }
    plutovg_canvas_set_fill_rule(t->canvas, PLUTOVG_FILL_RULE_NON_ZERO);
    across(t, 11.0F + s, d->q[3], d->foil);
    across(t, t->h - 10.0F, 1.0F, d->foil);
}

/** 12: a notebook held by an elastic band. */
static void notebook(target *t, const design *d, bool front) {
    static const uint32_t bands[] = {0U, 0x1F2124U, 0xB3261EU, 0xE8B321U, 0x2F6F8FU};
    const color c = (int)d->q[3] == 0 ? mixed(d->ink, d->ground, 0.6F) : rgb(bands[(int)d->q[3]], 1.0F);
    dots(t, (tile){0.0F, 0.0F, 4.0F, 5.0F, 0.5F, false}, 1.0F, 1.5F, dark(20));
    if (!front) {
        across(t, d->q[4], d->q[5], c);
        return;
    }
    const float w = d->q[2];
    const book_rect r = {t->w - d->q[1] - w, 0.0F, w, t->h};
    const stop round[] = {{0.0F, dark(102)}, {0.3F * w, light(51)}, {0.6F * w, dark(0)}, {w, dark(102)}};
    fill_shadow(t, (book_rect){r.x + 2.0F, -20.0F, w, t->h + 40.0F}, 0.0F, 0.0F, 4.0F, dark(68));
    fill(t, r, c);
    ramp(t, r, 90.0F, round, COUNT(round));
}

/** The capital letter of a small one, for Latin, Greek and Cyrillic. */
static int capital(int c) {
    if ((c >= 'a' && c <= 'z') || (c >= 0xE0 && c <= 0xFE && c != 0xF7) || (c >= 0x3B1 && c <= 0x3C9 && c != 0x3C2) ||
        (c >= 0x430 && c <= 0x44F)) {
        return c - 32;
    }
    if (c >= 0x450 && c <= 0x45F) {
        return c - 80;
    }
    if (c == 0x131) {
        return 'I';
    }
    // In these blocks capitals and small letters alternate
    const bool odd = (c >= 0x100 && c <= 0x137) || (c >= 0x14A && c <= 0x177);
    const bool even = (c >= 0x139 && c <= 0x148) || (c >= 0x179 && c <= 0x17E);
    return (odd && c % 2 == 1) || (even && c % 2 == 0) ? c - 1 : c;
}

/** Font of the large initial and the letter itself as a string. */
static lettering initial(const design *d, float size, char letter[8]) {
    const bool serif = (d->face >= BOOK_ASSET_SOURCE_SERIF && d->face <= BOOK_ASSET_PLAYFAIR);
    const size_t length = strlen(d->title);
    memset(letter, 0, 8U);
    if (length > 0U) {
        size_t n = 0U;
        const int c = capital(next_char(d->title, length, &n));
        memcpy(letter, d->title, n);
        if (c < 0x80) {
            letter[0] = (char)c;
            letter[1] = '\0';
        } else if (c < 0x800) {
            letter[0] = (char)(0xC0 | c >> 6);
            letter[1] = (char)(0x80 | (c & 0x3F));
        }
    }
    return (lettering){asset_font(serif ? BOOK_ASSET_INITIAL_SERIF : BOOK_ASSET_INITIAL_SANS), size, 0.0F};
}

float initial_width(const design *d, float size) {
    char letter[8];
    const lettering l = initial(d, size, letter);
    return text_width(&l, letter, strlen(letter));
}

book_rect initial_path(target *t, const design *d, float size, float line, float center, float top) {
    char letter[8];
    const lettering l = initial(d, size, letter);
    const float w = text_width(&l, letter, strlen(letter));
    const book_rect r = {center - w / 2.0F, top, w, line};
    turn(t, center, top + line / 2.0F, d->q[4]);
    text_path(t, &l, line, letter, strlen(letter), r.x, r.y);
    return r;
}

/** 13: the first letter of the title, large. The front shows the cover in it. */
static void large_initial(target *t, const design *d, bool front) {
    if (!front) {
        const float line = d->q[1] * 0.72F;
        plutovg_canvas_save(t->canvas);
        (void)initial_path(t, d, d->q[1], line, t->w / 2.0F, t->h - d->q[2] - line);
        pour(t, faded(d->ink, d->q[3]));
        plutovg_canvas_restore(t->canvas);
    }
}

/** 14: two grids of dots. The front leaves its place to the picture. */
static void dotted(target *t, const design *d, bool front) {
    if (!front) {
        const float s = d->q[1];
        const float r = s * d->q[2];
        dots(t, (tile){s * 0.5F, s * 0.5F * d->q[3], s, s, 0.5F, false}, r * d->q[4], r * d->q[4] + 0.6F, faded(d->ink, 0.2F * d->q[4]));
        dots(t, (tile){0.0F, 0.0F, s, s, 0.5F, false}, r, r + 0.6F, d->soft);
    }
}

/** Remainder that starts the voice curve. Test shelves count their podcasts, real permanent IDs are no numbers. */
static uint32_t voice_start(const char *id) {
    uint32_t rest = 0U;
    for (const char *s = id; *s != '\0'; s++) {
        if (*s < '0' || *s > '9') {
            return number(id, "") % 7U;
        }
        rest = (rest * 10U + (uint32_t)(*s - '0')) % 7U;
    }
    return rest;
}

/** 15: the curve of a voice, along the spine or across the front. */
static void voice(target *t, const design *d, bool front) {
    const char *id = d->info->id;
    const int count = 30 + (int)(number(id, "n") % 26U);
    const float round = (float)(number(id, "r") % 2U) * 2.5F;
    const float broad = 3.0F + (float)(number(id, "b") % 5U);
    const double start = (double)voice_start(id);
    const float length = front ? t->w - FOLD : 120.0F;
    const float height = front ? 0.20F * t->h : 0.62F * t->w * d->q[2];
    const float unit = length / (float)(count * 10);
    uint32_t z = number(id, "w");
    for (int i = 0; i < count; i++) {
        z = (z ^ z >> 11U) * 2654435761U;
        const double wave = fabs(sine((double)i * 0.31 + start));
        const float h = (8.0F + (float)((double)(z % 1000U) / 1000.0 * 84.0 * (0.35 + 0.65 * wave))) / 100.0F * height;
        const float at = ((float)(i * 10) + 2.0F) * unit;
        const float r = fminf(round, broad / 2.0F) * unit;
        if (front) {
            plutovg_canvas_round_rect(t->canvas, FOLD + at, 0.53F * t->h - h / 2.0F, broad * unit, h, r, r);
        } else {
            plutovg_canvas_round_rect(t->canvas, (t->w - h) / 2.0F, t->h - t->w - 128.0F + at, h, broad * unit, r, r);
        }
    }
    pour(t, faded(d->ink, front ? 0.5F : d->q[1]));
}

/** 16: leather at the ends of the spine and on the corners of the front. */
static void leather_corners(target *t, const design *d, bool front) {
    const color skin = rgb(0U, d->q[3] / 100.0F);
    if (!front) {
        const float s = d->q[1];
        across(t, 0.0F, s, skin);
        across(t, s, 1.0F, d->foil);
        across(t, s + 1.0F + d->q[4], 1.0F, d->foil);
        across(t, t->h - s - 1.0F, 1.0F, d->foil);
        across(t, t->h - s, s, skin);
        return;
    }
    for (int i = 0; i < 2; i++) {
        gradient g = {.count = 0, .repeats = false};
        add_stop(&g, d->q[2] - 0.2F, skin);
        add_stop(&g, d->q[2] + 0.2F, d->foil);
        add_stop(&g, d->q[2] + 0.8F, d->foil);
        if (d->q[4] > 0.0F) {
            add_stop(&g, d->q[2] + 1.2F, faded(d->ink, 0.0F));
            add_stop(&g, d->q[2] + d->q[4] + 0.8F, faded(d->ink, 0.0F));
        }
        add_stop(&g, d->q[2] + d->q[4] + 1.2F, d->foil);
        add_stop(&g, d->q[2] + d->q[4] + 1.8F, d->foil);
        add_stop(&g, d->q[2] + d->q[4] + 2.2F, faded(d->ink, 0.0F));
        fill_linear(t, whole(t), i == 0 ? 225.0F : 315.0F, &g);
    }
    fill(t, (book_rect){0.0F, 0.0F, 32.0F, t->h}, skin);
    fill(t, (book_rect){32.0F, 0.0F, 1.0F, t->h}, d->foil);
}

/** 17: rows of waves like scales. */
static void waves(target *t, const design *d, bool front) {
    (void)front;
    const float s = d->q[1];
    const float h = s * d->q[2];
    gradient g = {.count = 0, .repeats = false};
    add_stop(&g, 0.18F * s, faded(d->faint, 0.0F));
    add_stop(&g, 0.20F * s, d->faint);
    add_stop(&g, 0.29F * s, d->faint);
    add_stop(&g, 0.31F * s, faded(d->faint, 0.0F));
    add_stop(&g, 0.39F * s, faded(d->soft, 0.0F));
    add_stop(&g, 0.41F * s, d->soft);
    add_stop(&g, 0.47F * s, d->soft);
    add_stop(&g, 0.49F * s, faded(d->soft, 0.0F));
    fill_tiles(t, whole(t), &(tile){0.5F * s, 0.5F * h, s, h, 1.0F, false}, &g);
    fill_tiles(t, whole(t), &(tile){0.0F, 0.0F, s, h, 1.0F, false}, &g);
}

/** 18: a woven check. */
static void checks(target *t, const design *d, bool front) {
    static const float angles[] = {0.0F, 0.0F, 45.0F, 30.0F};
    (void)front;
    const float a = angles[(int)d->q[3]];
    bars(t, d, a, d->q[2], 1.5F * d->q[2], 1.5F * d->q[2] + d->q[4], 2.0F * d->q[2] + d->q[4]);
    bars(t, d, 90.0F + a, d->q[1], 1.5F * d->q[1], 1.5F * d->q[1] + d->q[4], 2.0F * d->q[1] + d->q[4]);
}

/** 19: rays of a sun, which is the picture on the front. */
static void rays(target *t, const design *d, bool front) {
    static const float widths[] = {4.0F, 5.0F, 6.0F, 7.5F, 9.0F, 10.0F, 12.0F};
    const float x = t->w * (front ? 0.53F : d->q[1] / 100.0F);
    const float y = t->h * (front ? 0.71F : 1.04F);
    const float reach = 1.5F * (t->w + t->h);
    const float step = widths[(int)d->q[2]];
    for (float a = 0.0F; a < 359.0F; a += 2.0F * step) {
        const double from = (double)a * PI / 180.0;
        const double to = (double)(a + step) * PI / 180.0;
        plutovg_canvas_move_to(t->canvas, x, y);
        plutovg_canvas_line_to(t->canvas, x + reach * (float)sine(from), y - reach * (float)cosine(from));
        plutovg_canvas_line_to(t->canvas, x + reach * (float)sine(to), y - reach * (float)cosine(to));
        plutovg_canvas_close_path(t->canvas);
    }
    pour(t, d->faint);
    if (!front) {
        disc(t, x, t->h + 0.015F * d->q[3], 0.225F * d->q[3], 0.0F, mixed(d->ink, d->ground, d->q[4] / 100.0F));
    }
}

/** 20: stripes along the book. */
static void pinstripes(target *t, const design *d, bool front) {
    (void)front;
    const float from = d->q[1] + d->q[2];
    bars(t, d, 90.0F, d->q[1], from, from + d->q[3], from + d->q[3] + d->q[4]);
}

void paint_ground(target *t, const design *d, bool front) {
    static void (*const grounds[])(target *, const design *, bool) = {
        NULL,        linen,    half_linen,    leather, title_plate, color_fields,    paper_band,
        circles,     stripes,  marbled,       wraparound, ornamental_frame, notebook, large_initial,
        dotted,      voice,    leather_corners, waves, checks,      rays,            pinstripes,
    };
    if (d->binding < COUNT(grounds)) {
        grounds[d->binding](t, d, front);
    } else {
        paint_drawing(t, d, front);
    }
}

float spine_foot(const design *d) {
    switch (d->binding) {
    case LINEN:
        return d->q[1] + d->q[2] + 2.0F;
    case LEATHER:
        return 26.0F;
    case PAPER_BAND:
        return d->q[1];
    case ORNAMENTAL_FRAME:
        return 10.0F;
    case LEATHER_CORNERS:
        return d->q[1] + 1.0F;
    default:
        return 0.0F;
    }
}

float medal_radius(const design *d, float side) {
    static const float radii[] = {-1.0F, -1.0F, 9.0F, 0.0F};
    const float r = radii[(int)d->q[5]];
    return r < 0.0F ? side / 2.0F : r;
}
