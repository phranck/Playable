/**
 * @file draw.c
 * @brief Fills, gradients, shadows and frames.
 */
#include "draw.h"
#include "exact.h"
#include <math.h>
#include <string.h>

/** Columns whose colors are computed together. */
#define BLOCK 64

color book_rgb(uint32_t hex, float alpha) {
    color c = {(float)((hex >> 16U) & 255U) / 255.0F, (float)((hex >> 8U) & 255U) / 255.0F, (float)(hex & 255U) / 255.0F,
               alpha};
    return c;
}

color book_dark(int alpha) { return book_rgb(0U, (float)alpha / 255.0F); }

color book_light(int alpha) { return book_rgb(0xFFFFFFU, (float)alpha / 255.0F); }

color book_faded(color c, float alpha) {
    c.a = alpha;
    return c;
}

color book_mixed(color a, color b, float share) {
    const float k = 1.0F - share;
    return (color){a.r * share + b.r * k, a.g * share + b.g * k, a.b * share + b.b * k, 1.0F};
}

void book_add_stop(gradient *g, float at, color c) {
    if (g->count < MAX_STOPS) {
        g->s[g->count].at = g->count > 0 ? fmaxf(at, g->s[g->count - 1].at) : at;
        g->s[g->count].c = c;
        g->count++;
    }
}

void book_add_stripe(gradient *g, float from, float to, color c) {
    const color none = book_faded(c, 0.0F);
    if (to > from) {
        book_add_stop(g, from - 0.2F, none);
        book_add_stop(g, from + 0.2F, c);
        book_add_stop(g, to - 0.2F, c);
        book_add_stop(g, to + 0.2F, none);
    }
}

bool book_target_open(target *t, float w, float h, float scale, uint8_t *pixels) {
    memset(t, 0, sizeof *t);
    if (!(w >= 1.0F && w <= 4096.0F && h >= 1.0F && h <= 4096.0F && scale >= 0.5F && scale <= 4.0F) || pixels == NULL) {
        return false;
    }
    t->w = w;
    t->h = h;
    t->scale = scale;
    t->pw = (int)lroundf(w * scale);
    t->ph = (int)lroundf(h * scale);
    t->px = (uint32_t *)(void *)pixels;
    memset(pixels, 0, (size_t)t->pw * (size_t)t->ph * 4U);
    t->surface = plutovg_surface_create_for_data(pixels, t->pw, t->ph, t->pw * 4);
    t->canvas = t->surface != NULL ? plutovg_canvas_create(t->surface) : NULL;
    if (t->canvas == NULL) {
        book_target_close(t);
        return false;
    }
    plutovg_canvas_scale(t->canvas, scale, scale);
    return true;
}

void book_target_close(target *t) {
    plutovg_canvas_destroy(t->canvas);
    plutovg_surface_destroy(t->surface);
    t->canvas = NULL;
    t->surface = NULL;
}

/** Premultiplies a color for blending. */
static premul weight(color c) { return (premul){c.b, c.g, c.r, 1.0F} * (c.a * 255.0F); }

/** Puts a premultiplied color over the pixel at a place. */
static inline void put(target *t, int x, int y, premul c) {
    blend(&t->px[(size_t)y * (size_t)t->pw + (size_t)x], c);
}

/** A gradient whose colors are ready for blending. */
typedef struct {
    float at[MAX_STOPS];
    premul c[MAX_STOPS];
    int count;
    float period; /**< Length after which it repeats, or 0. */
} blended;

/** Prepares a gradient, so that its colors are premultiplied only once. */
static blended prepared(const gradient *g) {
    blended p = {.count = g->count, .period = g->repeats ? g->s[g->count - 1].at : 0.0F};
    for (int i = 0; i < g->count; i++) {
        p.at[i] = g->s[i].at;
        p.c[i] = weight(g->s[i].c);
    }
    return p;
}

/** Color of a gradient at a position. */
static inline premul sample(const blended *g, float at) {
    if (g->period > 0.0F) {
        at -= floorf(at / g->period) * g->period;
    }
    if (at <= g->at[0]) {
        return g->c[0];
    }
    for (int i = 1; i < g->count; i++) {
        if (at < g->at[i]) {
            return g->c[i - 1] + (g->c[i] - g->c[i - 1]) * ((at - g->at[i - 1]) / (g->at[i] - g->at[i - 1]));
        }
    }
    return g->c[g->count - 1];
}

void book_pixel_range(float from, float size, float scale, int limit, int *first, int *last) {
    const int a = (int)ceilf(from * scale - 0.5F);
    const int b = (int)ceilf((from + size) * scale - 0.5F);
    *first = a < 0 ? 0 : a;
    *last = b > limit ? limit : b;
}

book_rect book_whole(const target *t) { return (book_rect){0.0F, 0.0F, t->w, t->h}; }

book_rect book_grown(book_rect r, float by) { return (book_rect){r.x - by, r.y - by, r.w + 2.0F * by, r.h + 2.0F * by}; }

void book_turn(target *t, float x, float y, float degrees) {
    const double a = (double)degrees * PI / 180.0;
    const float co = (float)book_cosine(a);
    const float si = (float)book_sine(a);
    const plutovg_matrix_t m = {co, si, -si, co, x - x * co + y * si, y - x * si - y * co};
    plutovg_canvas_transform(t->canvas, &m);
}

void book_pour(target *t, color c) {
    plutovg_canvas_set_rgba(t->canvas, c.r, c.g, c.b, c.a);
    plutovg_canvas_fill(t->canvas);
}

void book_trace(target *t, float width, color c) {
    plutovg_canvas_set_rgba(t->canvas, c.r, c.g, c.b, c.a);
    plutovg_canvas_set_line_width(t->canvas, width);
    plutovg_canvas_stroke(t->canvas);
}

void book_fill(target *t, book_rect r, color c) {
    plutovg_canvas_rect(t->canvas, r.x, r.y, r.w, r.h);
    book_pour(t, c);
}

void book_fill_round(target *t, book_rect r, float radius, color c) {
    const float k = fmaxf(0.0F, fminf(radius, fminf(r.w, r.h) / 2.0F));
    plutovg_canvas_round_rect(t->canvas, r.x, r.y, r.w, r.h, k, k);
    book_pour(t, c);
}

void book_ramp(target *t, book_rect r, float degrees, const stop *s, int n) {
    gradient g = {.count = 0, .repeats = false};
    for (int i = 0; i < n; i++) {
        book_add_stop(&g, s[i].at, s[i].c);
    }
    book_fill_linear(t, r, degrees, &g);
}

float book_linear_length(book_rect r, float degrees) {
    const double a = (double)degrees * PI / 180.0;
    return fabsf(r.w * (float)book_sine(a)) + fabsf(r.h * (float)book_cosine(a));
}

void book_fill_linear(target *t, book_rect r, float degrees, const gradient *g) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    book_pixel_range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    book_pixel_range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    const float quarter = degrees / 90.0F;
    const bool straight = fabsf(quarter - roundf(quarter)) < 1e-4F;
    const double a = (double)degrees * PI / 180.0;
    const float si = (float)book_sine(a);
    const float co = -(float)book_cosine(a);
    const float dx = straight ? roundf(si) : si;
    const float dy = straight ? roundf(co) : co;
    const float base = book_linear_length(r, degrees) / 2.0F - (r.x + r.w / 2.0F) * dx - (r.y + r.h / 2.0F) * dy;
    const blended ready = prepared(g);
    if (straight && fabsf(dx) > 0.5F) {
        // Every row is the same, so each column needs its color only once
        premul row[BLOCK];
        for (int left = x0; left < x1; left += BLOCK) {
            const int n = x1 - left < BLOCK ? x1 - left : BLOCK;
            for (int i = 0; i < n; i++) {
                row[i] = sample(&ready, base + ((float)(left + i) + 0.5F) / t->scale * dx);
            }
            for (int y = y0; y < y1; y++) {
                for (int i = 0; i < n; i++) {
                    put(t, left + i, y, row[i]);
                }
            }
        }
        return;
    }
    for (int y = y0; y < y1; y++) {
        const float along = base + ((float)y + 0.5F) / t->scale * dy;
        const premul c = sample(&ready, along);
        for (int x = x0; x < x1 && !(straight && c.w < CLEAR); x++) {
            put(t, x, y, straight ? c : sample(&ready, along + ((float)x + 0.5F) / t->scale * dx));
        }
    }
}

void book_fill_tiles(target *t, book_rect r, const tile *k, const gradient *g) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    book_pixel_range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    book_pixel_range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    const float reach = g->s[g->count - 1].at;
    const blended ready = prepared(g);
    for (int y = y0; y < y1; y++) {
        float v = ((float)y + 0.5F) / t->scale - r.y - k->y;
        v = (v - floorf(v / k->h) * k->h - k->h * k->middle) * (k->stretched ? k->w / k->h : 1.0F);
        for (int x = x0; fabsf(v) < reach && x < x1; x++) {
            float u = ((float)x + 0.5F) / t->scale - r.x - k->x;
            u -= floorf(u / k->w) * k->w + k->w / 2.0F;
            const float d = u * u + v * v;
            if (d < reach * reach) {
                put(t, x, y, sample(&ready, sqrtf(d)));
            }
        }
    }
}

/** Share of a blurred edge at a distance in standard deviations; an approximation of the normal distribution. */
static float soft(float x) {
    const float k = 1.0F / (1.0F + 0.33267F * fabsf(x));
    const float tail = 0.39894228F * (float)book_decay((double)(-x * x / 2.0F)) * k *
                       (0.4361836F + k * (-0.1201676F + k * 0.937298F));
    return x > 0.0F ? 1.0F - tail : tail;
}

void book_fill_shadow(target *t, book_rect r, float radius, float degrees, float blur, color c) {
    const float sigma = fmaxf(blur / 2.0F, 0.01F);
    const float round = fmaxf(0.0F, fminf(radius, fminf(r.w, r.h) / 2.0F));
    const double a = (double)degrees * PI / 180.0;
    const float co = (float)book_cosine(a);
    const float si = (float)book_sine(a);
    const float cx = r.x + r.w / 2.0F;
    const float cy = r.y + r.h / 2.0F;
    const float reach = sqrtf(r.w * r.w + r.h * r.h) / 2.0F + 3.0F * sigma;
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    book_pixel_range(cx - reach, 2.0F * reach, t->scale, t->pw, &x0, &x1);
    book_pixel_range(cy - reach, 2.0F * reach, t->scale, t->ph, &y0, &y1);
    for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
            const float px = ((float)x + 0.5F) / t->scale - cx;
            const float py = ((float)y + 0.5F) / t->scale - cy;
            // Distance to the edge of the rounded rectangle, negative inside
            const float u = fabsf(px * co + py * si) - r.w / 2.0F + round;
            const float v = fabsf(py * co - px * si) - r.h / 2.0F + round;
            const float ou = fmaxf(u, 0.0F);
            const float ov = fmaxf(v, 0.0F);
            const float d = (sqrtf(ou * ou + ov * ov) + fminf(fmaxf(u, v), 0.0F) - round) / sigma;
            if (d < 3.0F) {
                put(t, x, y, weight(book_faded(c, d < -3.0F ? c.a : c.a * soft(-d))));
            }
        }
    }
}

/**
 * Length of the dashes of a line. The gaps are as long.
 * @param length what lies between the two ends
 */
static float dash_length(float length, float width, bool dotted) {
    return dotted ? width : fminf(3.0F * width, fmaxf(width, length / 3.0F));
}

/** A dotted or dashed line from edge to edge. Both ends are marked, and the dashes between them lie evenly. */
static void dashes(plutovg_canvas_t *c, float x, float y, bool across, float length, float width, bool dotted) {
    const float room = length - 2.0F * width;
    const float dash = dash_length(room, width, dotted);
    if (room <= 0.0F) {
        return;
    }
    const float rest = room - floorf(room / dash) * dash;
    // An odd number of dashes and gaps begins with a gap, an even one with half a dash
    const bool odd = (int)(room / dash) % 2 == 1;
    const float first = width + (odd ? dash + rest / 2.0F : (dash + rest) / 2.0F);
    const float skip = odd ? 0.0F : dash;
    plutovg_canvas_rect(c, x, y, width, width);
    plutovg_canvas_rect(c, across ? x + length - width : x, across ? y : y + length - width, width, width);
    for (float at = first + skip - 2.0F * dash; at < width + room; at += 2.0F * dash) {
        const float from = fmaxf(at, width);
        const float size = fminf(at + dash, width + room) - from;
        if (size > 0.0F) {
            plutovg_canvas_rect(c, across ? x + from : x, across ? y : y + from, across ? size : width, across ? width : size);
        }
    }
}

void book_rule_line(target *t, float x, float y, float length, float width, line_style style, color c) {
    if (style == LINE_DOTTED || style == LINE_DASHED) {
        dashes(t->canvas, x, y, true, length, width, style == LINE_DOTTED);
        book_pour(t, c);
    } else if (style == LINE_DOUBLE && width >= 2.0F) {
        book_fill(t, (book_rect){x, y, length, width / 3.0F}, c);
        book_fill(t, (book_rect){x, y + width * 2.0F / 3.0F, length, width / 3.0F}, c);
    } else {
        book_fill(t, (book_rect){x, y, length, width}, c);
    }
}

/** A dotted or dashed frame with round corners: one line all the way around, its dashes spread evenly. */
static void dashes_around(target *t, book_rect r, float radius, float width, bool dotted, color c) {
    const float in = width / 2.0F;
    const float bend = radius - in;
    const float way = 2.0F * (r.w + r.h - 4.0F * radius) + 2.0F * (float)PI * bend;
    const float dash = dotted ? width : 3.0F * width;
    const float pairs = fmaxf(2.0F, floorf(way / (2.0F * dash)));
    const float pattern[] = {dash, way / pairs - dash};
    plutovg_canvas_round_rect(t->canvas, r.x + in, r.y + in, r.w - width, r.h - width, bend, bend);
    plutovg_canvas_set_dash(t->canvas, 0.0F, pattern, COUNT(pattern));
    book_trace(t, width, c);
    plutovg_canvas_set_dash(t->canvas, 0.0F, NULL, 0);
}

/** Moves a color towards white or black, as browsers shade the sides of a ridge. */
static color shaded(color c, float by) {
    const float most = fmaxf(c.r, fmaxf(c.g, c.b));
    if (most <= 0.0F) {
        return (color){0.33F, 0.33F, 0.33F, c.a};
    }
    const float k = fmaxf(0.0F, fminf(1.0F, most + by)) / most;
    return (color){c.r * k, c.g * k, c.b * k, c.a};
}

/** A raised frame: light from the upper left on an outer and an inner half. */
static void ridge(target *t, book_rect r, float width, color c) {
    const float half = width / 2.0F;
    const float step = 0.33F;
    // A color too dark for a darker side gets two lighter ones instead
    const bool black = c.r * c.r + c.g * c.g + c.b * c.b < 0.047F;
    const color shade = shaded(c, black ? step : -step);
    const color shine = shaded(black ? shade : c, step);
    for (int i = 0; i < 2; i++) {
        const book_rect o = book_grown(r, -half * (float)i);
        plutovg_canvas_t *v = t->canvas;
        for (int far = 0; far < 2; far++) {
            const float x = far == 1 ? o.x + o.w : o.x;
            const float y = far == 1 ? o.y + o.h : o.y;
            const float in = far == 1 ? -half : half;
            // Two sides that meet in this corner, cut slantwise at their other ends
            plutovg_canvas_move_to(v, x, y);
            plutovg_canvas_line_to(v, far == 1 ? o.x : o.x + o.w, y);
            plutovg_canvas_line_to(v, far == 1 ? o.x + half : o.x + o.w - half, y + in);
            plutovg_canvas_line_to(v, x + in, y + in);
            plutovg_canvas_line_to(v, x + in, far == 1 ? o.y + half : o.y + o.h - half);
            plutovg_canvas_line_to(v, x, far == 1 ? o.y : o.y + o.h);
            plutovg_canvas_close_path(v);
            book_pour(t, i == far ? shine : shade);
        }
    }
}

/** Ring between a rectangle and the same one made smaller on all sides. */
static void ring(plutovg_canvas_t *c, book_rect r, float radius, float width) {
    const float in = fmaxf(0.0F, radius - width);
    plutovg_canvas_round_rect(c, r.x, r.y, r.w, r.h, radius, radius);
    plutovg_canvas_round_rect(c, r.x + width, r.y + width, r.w - 2.0F * width, r.h - 2.0F * width, in, in);
}

void book_draw_frame(target *t, book_rect r, float radius, float width, line_style style, color c) {
    if (r.w <= 2.0F * width || r.h <= 2.0F * width) {
        return;
    }
    plutovg_canvas_t *v = t->canvas;
    const float k = fminf(radius, fminf(r.w, r.h) / 2.0F);
    const bool dotted = style == LINE_DOTTED;
    if (style == LINE_RIDGE) {
        ridge(t, r, width, c);
        return;
    }
    if ((dotted || style == LINE_DASHED) && k > width / 2.0F) {
        dashes_around(t, r, k, width, dotted, c);
        return;
    }
    if (dotted || style == LINE_DASHED) {
        dashes(v, r.x, r.y, true, r.w, width, dotted);
        dashes(v, r.x, r.y + r.h - width, true, r.w, width, dotted);
        dashes(v, r.x, r.y, false, r.h, width, dotted);
        dashes(v, r.x + r.w - width, r.y, false, r.h, width, dotted);
        book_pour(t, c);
        return;
    }
    plutovg_canvas_set_fill_rule(v, PLUTOVG_FILL_RULE_EVEN_ODD);
    if (style == LINE_DOUBLE && width >= 2.0F) {
        const float third = width / 3.0F;
        ring(v, r, k, third);
        ring(v, book_grown(r, -2.0F * third), fmaxf(0.0F, k - 2.0F * third), third);
    } else {
        ring(v, r, k, width);
    }
    book_pour(t, c);
    plutovg_canvas_set_fill_rule(v, PLUTOVG_FILL_RULE_NON_ZERO);
}
