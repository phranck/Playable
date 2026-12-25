/**
 * @file draw.c
 * @brief Fills, gradients, shadows and frames.
 */
#include "draw.h"
#include "exact.h"
#include <math.h>
#include <string.h>

/** Premultiplied color, components 0 to 255. */
typedef struct {
    float r, g, b, a;
} premul;

color rgb(uint32_t hex, float alpha) {
    color c = {(float)((hex >> 16U) & 255U) / 255.0F, (float)((hex >> 8U) & 255U) / 255.0F, (float)(hex & 255U) / 255.0F,
               alpha};
    return c;
}

color dark(int alpha) { return rgb(0U, (float)alpha / 255.0F); }

color light(int alpha) { return rgb(0xFFFFFFU, (float)alpha / 255.0F); }

color faded(color c, float alpha) {
    c.a = alpha;
    return c;
}

color mixed(color a, color b, float share) {
    const float k = 1.0F - share;
    return (color){a.r * share + b.r * k, a.g * share + b.g * k, a.b * share + b.b * k, 1.0F};
}

void add_stop(gradient *g, float at, color c) {
    if (g->count < MAX_STOPS) {
        g->s[g->count].at = g->count > 0 ? fmaxf(at, g->s[g->count - 1].at) : at;
        g->s[g->count].c = c;
        g->count++;
    }
}

void add_stripe(gradient *g, float from, float to, color c) {
    const color none = faded(c, 0.0F);
    if (to > from) {
        add_stop(g, from - 0.2F, none);
        add_stop(g, from + 0.2F, c);
        add_stop(g, to - 0.2F, c);
        add_stop(g, to + 0.2F, none);
    }
}

bool target_open(target *t, float w, float h, float scale, uint8_t *pixels) {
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
        target_close(t);
        return false;
    }
    plutovg_canvas_scale(t->canvas, scale, scale);
    return true;
}

void target_close(target *t) {
    plutovg_canvas_destroy(t->canvas);
    plutovg_surface_destroy(t->surface);
    t->canvas = NULL;
    t->surface = NULL;
}

/** Premultiplies a color for blending. */
static premul weight(color c) {
    premul p = {c.r * c.a * 255.0F, c.g * c.a * 255.0F, c.b * c.a * 255.0F, c.a * 255.0F};
    return p;
}

void blend(uint32_t *d, float r, float g, float b, float a) {
    if (a < 0.25F) {
        return;
    }
    const uint32_t v = *d;
    const float k = 1.0F - a / 255.0F;
    *d = ((uint32_t)(a + (float)(v >> 24U) * k + 0.5F) << 24U) |
         ((uint32_t)(r + (float)((v >> 16U) & 255U) * k + 0.5F) << 16U) |
         ((uint32_t)(g + (float)((v >> 8U) & 255U) * k + 0.5F) << 8U) | (uint32_t)(b + (float)(v & 255U) * k + 0.5F);
}

/** Puts a premultiplied color over the pixel at a place. */
static inline void put(target *t, int x, int y, premul c) {
    blend(&t->px[(size_t)y * (size_t)t->pw + (size_t)x], c.r, c.g, c.b, c.a);
}

/** Color of a gradient at a position. */
static premul sample(const gradient *g, float at) {
    const stop *s = g->s;
    const int n = g->count;
    if (g->repeats) {
        const float period = s[n - 1].at;
        at -= floorf(at / period) * period;
    }
    if (at <= s[0].at) {
        return weight(s[0].c);
    }
    for (int i = 1; i < n; i++) {
        if (at < s[i].at) {
            const premul a = weight(s[i - 1].c);
            const premul b = weight(s[i].c);
            const float f = (at - s[i - 1].at) / (s[i].at - s[i - 1].at);
            const premul p = {a.r + (b.r - a.r) * f, a.g + (b.g - a.g) * f, a.b + (b.b - a.b) * f, a.a + (b.a - a.a) * f};
            return p;
        }
    }
    return weight(s[n - 1].c);
}

void pixel_range(float from, float size, float scale, int limit, int *first, int *last) {
    const int a = (int)ceilf(from * scale - 0.5F);
    const int b = (int)ceilf((from + size) * scale - 0.5F);
    *first = a < 0 ? 0 : a;
    *last = b > limit ? limit : b;
}

book_rect whole(const target *t) { return (book_rect){0.0F, 0.0F, t->w, t->h}; }

book_rect grown(book_rect r, float by) { return (book_rect){r.x - by, r.y - by, r.w + 2.0F * by, r.h + 2.0F * by}; }

void turn(target *t, float x, float y, float degrees) {
    const double a = (double)degrees * PI / 180.0;
    const float co = (float)cosine(a);
    const float si = (float)sine(a);
    const plutovg_matrix_t m = {co, si, -si, co, x - x * co + y * si, y - x * si - y * co};
    plutovg_canvas_transform(t->canvas, &m);
}

void pour(target *t, color c) {
    plutovg_canvas_set_rgba(t->canvas, c.r, c.g, c.b, c.a);
    plutovg_canvas_fill(t->canvas);
}

void trace(target *t, float width, color c) {
    plutovg_canvas_set_rgba(t->canvas, c.r, c.g, c.b, c.a);
    plutovg_canvas_set_line_width(t->canvas, width);
    plutovg_canvas_stroke(t->canvas);
}

void fill(target *t, book_rect r, color c) {
    plutovg_canvas_rect(t->canvas, r.x, r.y, r.w, r.h);
    pour(t, c);
}

void fill_round(target *t, book_rect r, float radius, color c) {
    const float k = fmaxf(0.0F, fminf(radius, fminf(r.w, r.h) / 2.0F));
    plutovg_canvas_round_rect(t->canvas, r.x, r.y, r.w, r.h, k, k);
    pour(t, c);
}

void ramp(target *t, book_rect r, float degrees, const stop *s, int n) {
    gradient g = {.count = 0, .repeats = false};
    for (int i = 0; i < n; i++) {
        add_stop(&g, s[i].at, s[i].c);
    }
    fill_linear(t, r, degrees, &g);
}

float linear_length(book_rect r, float degrees) {
    const double a = (double)degrees * PI / 180.0;
    return fabsf(r.w * (float)sine(a)) + fabsf(r.h * (float)cosine(a));
}

void fill_linear(target *t, book_rect r, float degrees, const gradient *g) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    pixel_range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    pixel_range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    const float quarter = degrees / 90.0F;
    const bool straight = fabsf(quarter - roundf(quarter)) < 1e-4F;
    const double a = (double)degrees * PI / 180.0;
    const float si = (float)sine(a);
    const float co = -(float)cosine(a);
    const float dx = straight ? roundf(si) : si;
    const float dy = straight ? roundf(co) : co;
    const float base = linear_length(r, degrees) / 2.0F - (r.x + r.w / 2.0F) * dx - (r.y + r.h / 2.0F) * dy;
    if (straight && fabsf(dx) > 0.5F) {
        // Every row is the same, so each column needs its color only once
        for (int x = x0; x < x1; x++) {
            const premul c = sample(g, base + ((float)x + 0.5F) / t->scale * dx);
            for (int y = y0; c.a >= 0.25F && y < y1; y++) {
                put(t, x, y, c);
            }
        }
        return;
    }
    for (int y = y0; y < y1; y++) {
        const float along = base + ((float)y + 0.5F) / t->scale * dy;
        const premul c = sample(g, along);
        for (int x = x0; x < x1; x++) {
            put(t, x, y, straight ? c : sample(g, along + ((float)x + 0.5F) / t->scale * dx));
        }
    }
}

void fill_tiles(target *t, book_rect r, const tile *k, const gradient *g) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    pixel_range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    pixel_range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    const float reach = g->s[g->count - 1].at;
    for (int y = y0; y < y1; y++) {
        float v = ((float)y + 0.5F) / t->scale - r.y - k->y;
        v = (v - floorf(v / k->h) * k->h - k->h * k->middle) * (k->stretched ? k->w / k->h : 1.0F);
        for (int x = x0; fabsf(v) < reach && x < x1; x++) {
            float u = ((float)x + 0.5F) / t->scale - r.x - k->x;
            u -= floorf(u / k->w) * k->w + k->w / 2.0F;
            const float d = u * u + v * v;
            if (d < reach * reach) {
                put(t, x, y, sample(g, sqrtf(d)));
            }
        }
    }
}

/** Share of a blurred edge at a distance in standard deviations; an approximation of the normal distribution. */
static float soft(float x) {
    const float k = 1.0F / (1.0F + 0.33267F * fabsf(x));
    const float tail = 0.39894228F * (float)decay((double)(-x * x / 2.0F)) * k * (0.4361836F + k * (-0.1201676F + k * 0.937298F));
    return x > 0.0F ? 1.0F - tail : tail;
}

void fill_shadow(target *t, book_rect r, float radius, float degrees, float blur, color c) {
    const float sigma = fmaxf(blur / 2.0F, 0.01F);
    const float round = fmaxf(0.0F, fminf(radius, fminf(r.w, r.h) / 2.0F));
    const double a = (double)degrees * PI / 180.0;
    const float co = (float)cosine(a);
    const float si = (float)sine(a);
    const float cx = r.x + r.w / 2.0F;
    const float cy = r.y + r.h / 2.0F;
    const float reach = sqrtf(r.w * r.w + r.h * r.h) / 2.0F + 3.0F * sigma;
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    pixel_range(cx - reach, 2.0F * reach, t->scale, t->pw, &x0, &x1);
    pixel_range(cy - reach, 2.0F * reach, t->scale, t->ph, &y0, &y1);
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
                put(t, x, y, weight(faded(c, d < -3.0F ? c.a : c.a * soft(-d))));
            }
        }
    }
}

/** Marks along one side of a dotted or dashed frame, spread evenly between both ends. */
static void marks(plutovg_canvas_t *c, float x, float y, float dx, float dy, float length, float width, bool dotted) {
    const float unit = dotted ? width : 2.0F * width;
    if (length < unit) {
        return;
    }
    const int gaps = (int)fmaxf(1.0F, roundf((length - unit) / (dotted ? 2.0F * unit : 1.5F * unit)));
    const float pitch = (length - unit) / (float)gaps;
    for (int i = 0; i <= gaps; i++) {
        const float at = (float)i * pitch;
        if (dotted) {
            plutovg_canvas_circle(c, x + dx * at + width / 2.0F, y + dy * at + width / 2.0F, width / 2.0F);
        } else {
            plutovg_canvas_rect(c, x + dx * at, y + dy * at, dx > 0.0F ? unit : width, dy > 0.0F ? unit : width);
        }
    }
}

void rule_line(target *t, float x, float y, float length, float width, line_style style, color c) {
    if (style == LINE_DOTTED || style == LINE_DASHED) {
        marks(t->canvas, x, y, 1.0F, 0.0F, length, width, style == LINE_DOTTED);
        pour(t, c);
    } else if (style == LINE_DOUBLE && width >= 2.0F) {
        fill(t, (book_rect){x, y, length, width / 3.0F}, c);
        fill(t, (book_rect){x, y + width * 2.0F / 3.0F, length, width / 3.0F}, c);
    } else {
        fill(t, (book_rect){x, y, length, width}, c);
    }
}

/** Marks along the round corners of a dotted or dashed frame. */
static void corner_marks(plutovg_canvas_t *c, book_rect r, float radius, float width, bool dotted) {
    const float unit = dotted ? width : 2.0F * width;
    const float way = (radius - width / 2.0F) * (float)PI / 2.0F;
    const int count = (int)(way / (dotted ? 2.0F * unit : 2.5F * unit));
    for (int side = 0; side < 4; side++) {
        const float cx = side == 0 || side == 3 ? r.x + r.w - radius : r.x + radius;
        const float cy = side < 2 ? r.y + r.h - radius : r.y + radius;
        for (int i = 1; i <= count; i++) {
            const double a = PI / 2.0 * ((double)side + (double)i / (double)(count + 1));
            const float co = (float)cosine(a);
            const float si = (float)sine(a);
            const float x = cx + (radius - width / 2.0F) * co;
            const float y = cy + (radius - width / 2.0F) * si;
            if (dotted) {
                plutovg_canvas_circle(c, x, y, width / 2.0F);
                continue;
            }
            const float ax = si * unit / 2.0F;
            const float ay = -co * unit / 2.0F;
            const float bx = co * width / 2.0F;
            const float by = si * width / 2.0F;
            plutovg_canvas_move_to(c, x - ax - bx, y - ay - by);
            plutovg_canvas_line_to(c, x + ax - bx, y + ay - by);
            plutovg_canvas_line_to(c, x + ax + bx, y + ay + by);
            plutovg_canvas_line_to(c, x - ax + bx, y - ay + by);
            plutovg_canvas_close_path(c);
        }
    }
}

/** Ring between a rectangle and the same one made smaller on all sides. */
static void ring(plutovg_canvas_t *c, book_rect r, float radius, float width) {
    const float in = fmaxf(0.0F, radius - width);
    plutovg_canvas_round_rect(c, r.x, r.y, r.w, r.h, radius, radius);
    plutovg_canvas_round_rect(c, r.x + width, r.y + width, r.w - 2.0F * width, r.h - 2.0F * width, in, in);
}

void frame(target *t, book_rect r, float radius, float width, line_style style, color c) {
    if (r.w <= 2.0F * width || r.h <= 2.0F * width) {
        return;
    }
    plutovg_canvas_t *v = t->canvas;
    const float k = fminf(radius, fminf(r.w, r.h) / 2.0F);
    const bool dotted = style == LINE_DOTTED;
    if (dotted || style == LINE_DASHED) {
        marks(v, r.x + k, r.y, 1.0F, 0.0F, r.w - 2.0F * k, width, dotted);
        marks(v, r.x + k, r.y + r.h - width, 1.0F, 0.0F, r.w - 2.0F * k, width, dotted);
        marks(v, r.x, r.y + k, 0.0F, 1.0F, r.h - 2.0F * k, width, dotted);
        marks(v, r.x + r.w - width, r.y + k, 0.0F, 1.0F, r.h - 2.0F * k, width, dotted);
        if (k > width) {
            corner_marks(v, r, k, width, dotted);
        }
        pour(t, c);
        return;
    }
    plutovg_canvas_set_fill_rule(v, PLUTOVG_FILL_RULE_EVEN_ODD);
    if (style == LINE_DOUBLE && width >= 2.0F) {
        const float third = width / 3.0F;
        ring(v, r, k, third);
        ring(v, grown(r, -2.0F * third), fmaxf(0.0F, k - 2.0F * third), third);
    } else {
        ring(v, r, k, width);
    }
    pour(t, c);
    plutovg_canvas_set_fill_rule(v, PLUTOVG_FILL_RULE_NON_ZERO);
    if (style == LINE_RIDGE) {
        // The half turned away from the light lies darker
        const float half = width / 2.0F;
        const color s = dark(90);
        fill(t, (book_rect){r.x, r.y + r.h - half, r.w, half}, s);
        fill(t, (book_rect){r.x + r.w - half, r.y, half, r.h - half}, s);
        fill(t, (book_rect){r.x + half, r.y + half, r.w - width, half}, s);
        fill(t, (book_rect){r.x + half, r.y + width, half, r.h - 2.0F * width}, s);
    }
}
