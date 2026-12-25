/**
 * @file draw.c
 * @brief Fills, gradients, shadows and images.
 */
#include "draw.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

/** Premultiplied color, components 0 to 255. */
typedef struct {
    float r, g, b, a;
} premul;

static const float PI = 3.14159265F;

color rgb(uint32_t hex, float alpha) {
    color c = {(float)((hex >> 16U) & 255U) / 255.0F, (float)((hex >> 8U) & 255U) / 255.0F, (float)(hex & 255U) / 255.0F,
               alpha};
    return c;
}

color dark(int alpha) { return rgb(0U, (float)alpha / 255.0F); }

color light(int alpha) { return rgb(0xFFFFFFU, (float)alpha / 255.0F); }

void add_stop(gradient *g, float at, color c) {
    if (g->count < MAX_STOPS) {
        g->s[g->count].at = g->count > 0 ? fmaxf(at, g->s[g->count - 1].at) : at;
        g->s[g->count].c = c;
        g->count++;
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

/** Puts a premultiplied color over a pixel. */
static inline void blend(uint32_t *d, premul c) {
    if (c.a < 0.25F) {
        return;
    }
    const uint32_t v = *d;
    const float k = 1.0F - c.a / 255.0F;
    const uint32_t a = (uint32_t)(c.a + (float)(v >> 24U) * k + 0.5F);
    const uint32_t r = (uint32_t)(c.r + (float)((v >> 16U) & 255U) * k + 0.5F);
    const uint32_t g = (uint32_t)(c.g + (float)((v >> 8U) & 255U) * k + 0.5F);
    const uint32_t b = (uint32_t)(c.b + (float)(v & 255U) * k + 0.5F);
    *d = (a << 24U) | (r << 16U) | (g << 8U) | b;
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

/** Pixel columns or rows whose centers lie between two positions, cut to the target. */
static void range(float from, float size, float scale, int limit, int *first, int *last) {
    const int a = (int)ceilf(from * scale - 0.5F);
    const int b = (int)ceilf((from + size) * scale - 0.5F);
    *first = a < 0 ? 0 : a;
    *last = b > limit ? limit : b;
}

void fill(target *t, book_rect r, color c) {
    plutovg_canvas_set_rgba(t->canvas, c.r, c.g, c.b, c.a);
    plutovg_canvas_fill_rect(t->canvas, r.x, r.y, r.w, r.h);
}

float linear_length(book_rect r, float degrees) {
    const float a = degrees * PI / 180.0F;
    return fabsf(r.w * sinf(a)) + fabsf(r.h * cosf(a));
}

void fill_linear(target *t, book_rect r, float degrees, const gradient *g) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    const float quarter = degrees / 90.0F;
    const bool straight = fabsf(quarter - roundf(quarter)) < 1e-4F;
    const float a = degrees * PI / 180.0F;
    const float dx = straight ? roundf(sinf(a)) : sinf(a);
    const float dy = straight ? roundf(-cosf(a)) : -cosf(a);
    const float base = linear_length(r, degrees) / 2.0F - (r.x + r.w / 2.0F) * dx - (r.y + r.h / 2.0F) * dy;
    if (straight && fabsf(dx) > 0.5F) {
        // Every row is the same, so each column needs its color only once
        for (int x = x0; x < x1; x++) {
            const premul c = sample(g, base + ((float)x + 0.5F) / t->scale * dx);
            for (int y = y0; c.a >= 0.25F && y < y1; y++) {
                blend(&t->px[(size_t)y * (size_t)t->pw + (size_t)x], c);
            }
        }
        return;
    }
    for (int y = y0; y < y1; y++) {
        uint32_t *row = &t->px[(size_t)y * (size_t)t->pw];
        const float along = base + ((float)y + 0.5F) / t->scale * dy;
        const premul c = sample(g, along);
        for (int x = x0; x < x1; x++) {
            blend(&row[x], straight ? c : sample(g, along + ((float)x + 0.5F) / t->scale * dx));
        }
    }
}

void fill_dots(target *t, book_rect r, float ox, float oy, float tw, float th, const gradient *g) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    const float reach = g->s[g->count - 1].at;
    for (int y = y0; y < y1; y++) {
        float v = ((float)y + 0.5F) / t->scale - r.y - oy;
        v = (v - floorf(v / th) * th - th / 2.0F) * tw / th;
        for (int x = x0; fabsf(v) < reach && x < x1; x++) {
            float u = ((float)x + 0.5F) / t->scale - r.x - ox;
            u -= floorf(u / tw) * tw + tw / 2.0F;
            const float d = u * u + v * v;
            if (d < reach * reach) {
                blend(&t->px[(size_t)y * (size_t)t->pw + (size_t)x], sample(g, sqrtf(d)));
            }
        }
    }
}

/** Share of a blurred edge at a distance in standard deviations; an approximation of the normal distribution. */
static float soft(float x) {
    const float k = 1.0F / (1.0F + 0.33267F * fabsf(x));
    const float tail = 0.39894228F * expf(-x * x / 2.0F) * k * (0.4361836F + k * (-0.1201676F + k * 0.937298F));
    return x > 0.0F ? 1.0F - tail : tail;
}

void fill_shadow(target *t, book_rect r, float degrees, float blur, color c) {
    const float sigma = fmaxf(blur / 2.0F, 0.01F);
    const float a = degrees * PI / 180.0F;
    const float co = cosf(a);
    const float si = sinf(a);
    const float cx = r.x + r.w / 2.0F;
    const float cy = r.y + r.h / 2.0F;
    const float reach = hypotf(r.w, r.h) / 2.0F + 3.0F * sigma;
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    range(cx - reach, 2.0F * reach, t->scale, t->pw, &x0, &x1);
    range(cy - reach, 2.0F * reach, t->scale, t->ph, &y0, &y1);
    for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
            const float px = ((float)x + 0.5F) / t->scale - cx;
            const float py = ((float)y + 0.5F) / t->scale - cy;
            const float u = fabsf(px * co + py * si);
            const float v = fabsf(py * co - px * si);
            if (u > r.w / 2.0F + 3.0F * sigma || v > r.h / 2.0F + 3.0F * sigma) {
                continue;
            }
            const float share = (soft((u + r.w / 2.0F) / sigma) - soft((u - r.w / 2.0F) / sigma)) *
                                (soft((v + r.h / 2.0F) / sigma) - soft((v - r.h / 2.0F) / sigma));
            color s = c;
            s.a *= share;
            blend(&t->px[(size_t)y * (size_t)t->pw + (size_t)x], weight(s));
        }
    }
}

/** One side of a dotted or dashed frame, the marks spread evenly between both ends. */
static void marks(plutovg_canvas_t *c, float x, float y, float dx, float dy, float length, float width, bool dotted) {
    const float unit = dotted ? width : 2.0F * width;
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

/** Ring between a rectangle and the same one made smaller on all sides. */
static void ring(plutovg_canvas_t *c, book_rect r, float width) {
    plutovg_canvas_rect(c, r.x, r.y, r.w, r.h);
    plutovg_canvas_rect(c, r.x + width, r.y + width, r.w - 2.0F * width, r.h - 2.0F * width);
}

void frame(target *t, book_rect r, float width, line_style style, color c) {
    plutovg_canvas_t *v = t->canvas;
    plutovg_canvas_set_rgba(v, c.r, c.g, c.b, c.a);
    plutovg_canvas_set_fill_rule(v, PLUTOVG_FILL_RULE_EVEN_ODD);
    if (style == LINE_DOTTED || style == LINE_DASHED) {
        plutovg_canvas_set_fill_rule(v, PLUTOVG_FILL_RULE_NON_ZERO);
        marks(v, r.x, r.y, 1.0F, 0.0F, r.w, width, style == LINE_DOTTED);
        marks(v, r.x, r.y + r.h - width, 1.0F, 0.0F, r.w, width, style == LINE_DOTTED);
        marks(v, r.x, r.y, 0.0F, 1.0F, r.h, width, style == LINE_DOTTED);
        marks(v, r.x + r.w - width, r.y, 0.0F, 1.0F, r.h, width, style == LINE_DOTTED);
    } else if (style == LINE_DOUBLE) {
        const float third = width / 3.0F;
        ring(v, r, third);
        const book_rect in = {r.x + 2.0F * third, r.y + 2.0F * third, r.w - 4.0F * third, r.h - 4.0F * third};
        ring(v, in, third);
    } else {
        ring(v, r, width);
    }
    plutovg_canvas_fill(v);
    if (style == LINE_RIDGE) {
        // The half turned away from the light lies darker
        const float half = width / 2.0F;
        const color s = dark(90);
        fill(t, (book_rect){r.x, r.y + r.h - half, r.w, half}, s);
        fill(t, (book_rect){r.x + r.w - half, r.y, half, r.h - half}, s);
        fill(t, (book_rect){r.x + half, r.y + half, r.w - width, half}, s);
        fill(t, (book_rect){r.x + half, r.y + width, half, r.h - 2.0F * width}, s);
    }
    plutovg_canvas_set_fill_rule(v, PLUTOVG_FILL_RULE_NON_ZERO);
}

/** Shares every source pixel has in one target pixel along one axis. */
static int shares(int source, float start, float ratio, int at, float *out, int room, int *first) {
    const float reach = fmaxf(ratio, 1.0F);
    const float center = start + ((float)at + 0.5F) * ratio - 0.5F;
    const int a = (int)ceilf(center - reach);
    float sum = 0.0F;
    int n = 0;
    *first = a;
    for (int i = a; (float)i <= center + reach && n < room; i++) {
        out[n] = i < 0 || i >= source ? 0.0F : fmaxf(0.0F, 1.0F - fabsf((float)i - center) / reach);
        sum += out[n];
        n++;
    }
    for (int i = 0; i < n; i++) {
        out[i] = sum > 0.0F ? out[i] / sum : 0.0F;
    }
    return n;
}

/** Most source pixels one target pixel can gather along one axis. */
#define MAX_SHARES 256

plutovg_surface_t *resized(plutovg_surface_t *image, int w, int h) {
    if (image == NULL || w < 1 || h < 1 || w > 16384 || h > 16384) {
        return NULL;
    }
    const int sw = plutovg_surface_get_width(image);
    const int sh = plutovg_surface_get_height(image);
    const size_t stride = (size_t)plutovg_surface_get_stride(image);
    const uint8_t *src = plutovg_surface_get_data(image);
    const float ratio = fminf((float)sw / (float)w, (float)sh / (float)h);
    const float left = ((float)sw - ratio * (float)w) / 2.0F;
    const float top = ((float)sh - ratio * (float)h) / 2.0F;
    float *mid = malloc((size_t)w * (size_t)sh * 4U * sizeof *mid);
    plutovg_surface_t *out = plutovg_surface_create(w, h);
    if (mid == NULL || out == NULL) {
        free(mid);
        plutovg_surface_destroy(out);
        return NULL;
    }
    float part[MAX_SHARES];
    for (int x = 0; x < w; x++) {
        int first = 0;
        const int n = shares(sw, left, ratio, x, part, MAX_SHARES, &first);
        for (int y = 0; y < sh; y++) {
            float sum[4] = {0.0F, 0.0F, 0.0F, 0.0F};
            for (int i = 0; i < n; i++) {
                if (part[i] > 0.0F) {
                    const uint8_t *p = &src[(size_t)y * stride + (size_t)(first + i) * 4U];
                    for (int k = 0; k < 4; k++) {
                        sum[k] += part[i] * (float)p[k];
                    }
                }
            }
            memcpy(&mid[((size_t)y * (size_t)w + (size_t)x) * 4U], sum, sizeof sum);
        }
    }
    uint8_t *dst = plutovg_surface_get_data(out);
    const size_t out_stride = (size_t)plutovg_surface_get_stride(out);
    for (int y = 0; y < h; y++) {
        int first = 0;
        const int n = shares(sh, top, ratio, y, part, MAX_SHARES, &first);
        for (int x = 0; x < w * 4; x++) {
            float sum = 0.0F;
            for (int i = 0; i < n; i++) {
                if (part[i] > 0.0F) {
                    sum += part[i] * mid[(size_t)(first + i) * (size_t)w * 4U + (size_t)x];
                }
            }
            dst[(size_t)y * out_stride + (size_t)x] = (uint8_t)(fminf(sum, 255.0F) + 0.5F);
        }
    }
    free(mid);
    return out;
}

/** Reads a premultiplied pixel scaled by an opacity. */
static premul pixel(const plutovg_surface_t *s, int x, int y, float opacity) {
    const uint8_t *p = &plutovg_surface_get_data(s)[(size_t)y * (size_t)plutovg_surface_get_stride(s) + (size_t)x * 4U];
    const premul c = {(float)p[2] * opacity, (float)p[1] * opacity, (float)p[0] * opacity, (float)p[3] * opacity};
    return c;
}

/** Blend of the four pixels around a position; outside of the image its edge continues. */
static uint32_t between(const plutovg_surface_t *s, float x, float y, float opacity) {
    const int w = plutovg_surface_get_width(s);
    const int h = plutovg_surface_get_height(s);
    const float px = fmaxf(0.0F, fminf(x - 0.5F, (float)(w - 1)));
    const float py = fmaxf(0.0F, fminf(y - 0.5F, (float)(h - 1)));
    const int ix = (int)px;
    const int iy = (int)py;
    const float fx = px - (float)ix;
    const float fy = py - (float)iy;
    const int nx = ix + 1 < w ? ix + 1 : ix;
    const int ny = iy + 1 < h ? iy + 1 : iy;
    const premul a = pixel(s, ix, iy, opacity * (1.0F - fx) * (1.0F - fy));
    const premul b = pixel(s, nx, iy, opacity * fx * (1.0F - fy));
    const premul c = pixel(s, ix, ny, opacity * (1.0F - fx) * fy);
    const premul d = pixel(s, nx, ny, opacity * fx * fy);
    return ((uint32_t)(a.a + b.a + c.a + d.a + 0.5F) << 24U) | ((uint32_t)(a.r + b.r + c.r + d.r + 0.5F) << 16U) |
           ((uint32_t)(a.g + b.g + c.g + d.g + 0.5F) << 8U) | (uint32_t)(a.b + b.b + c.b + d.b + 0.5F);
}

void fill_image(target *t, plutovg_surface_t *image, book_rect r, float opacity) {
    const int w = (int)ceilf(r.w * t->scale);
    const int h = (int)ceilf(r.h * t->scale);
    plutovg_surface_t *fit = resized(image, w, h);
    plutovg_surface_t *layer = plutovg_surface_create(t->pw, t->ph);
    plutovg_matrix_t m;
    plutovg_matrix_t back;
    plutovg_canvas_get_matrix(t->canvas, &m);
    if (fit != NULL && layer != NULL && plutovg_matrix_invert(&m, &back)) {
        // PlutoVG picks single pixels when an image is turned, so the turned image is computed here
        uint8_t *px = plutovg_surface_get_data(layer);
        const size_t stride = (size_t)plutovg_surface_get_stride(layer);
        const plutovg_rect_t box = {r.x, r.y, r.w, r.h};
        plutovg_rect_t out;
        int x0 = 0;
        int x1 = 0;
        int y0 = 0;
        int y1 = 0;
        plutovg_matrix_map_rect(&m, &box, &out);
        range(out.x - 1.0F, out.w + 2.0F, 1.0F, t->pw, &x0, &x1);
        range(out.y - 1.0F, out.h + 2.0F, 1.0F, t->ph, &y0, &y1);
        for (int y = y0; y < y1; y++) {
            for (int x = x0; x < x1; x++) {
                float u = 0.0F;
                float v = 0.0F;
                plutovg_matrix_map(&back, (float)x + 0.5F, (float)y + 0.5F, &u, &v);
                const uint32_t c = between(fit, (u - r.x) / r.w * (float)w, (v - r.y) / r.h * (float)h, opacity);
                memcpy(&px[(size_t)y * stride + (size_t)x * 4U], &c, sizeof c);
            }
        }
        plutovg_canvas_set_texture(t->canvas, layer, PLUTOVG_TEXTURE_TYPE_PLAIN, 1.0F, &back);
        plutovg_canvas_fill(t->canvas);
        plutovg_canvas_set_rgb(t->canvas, 0.0F, 0.0F, 0.0F);
    } else {
        plutovg_canvas_new_path(t->canvas);
    }
    plutovg_surface_destroy(layer);
    plutovg_surface_destroy(fit);
}

void place_image(target *t, plutovg_surface_t *image, book_rect r, float opacity, float fade) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    plutovg_surface_t *fit = resized(image, x1 - x0, y1 - y0);
    for (int y = y0; fit != NULL && y < y1; y++) {
        const float in = ((float)(y - y0) + 0.5F) / t->scale;
        const float o = opacity * (fade > 0.0F ? fminf(1.0F, in / fade) : 1.0F);
        for (int x = x0; x < x1; x++) {
            blend(&t->px[(size_t)y * (size_t)t->pw + (size_t)x], pixel(fit, x - x0, y - y0, o));
        }
    }
    plutovg_surface_destroy(fit);
}

/** Scales a pixel of the target by an alpha of 0 to 255. */
static void fade_pixel(uint32_t *d, float alpha) {
    const float k = alpha / 255.0F;
    uint32_t v = 0U;
    for (uint32_t shift = 0U; shift < 32U; shift += 8U) {
        v |= (uint32_t)((float)((*d >> shift) & 255U) * k + 0.5F) << shift;
    }
    *d = v;
}

void edge_strip(target *t, plutovg_surface_t *image, float offset, float width, float height, bool bottom, bool mask) {
    const int w = (int)lroundf(width * t->scale);
    const int h = (int)lroundf(height * t->scale);
    plutovg_surface_t *fit = resized(image, w, h);
    const int shift = (int)lroundf(offset * t->scale) % w;
    const int top = bottom ? t->ph - h : 0;
    for (int y = 0; fit != NULL && y < h; y++) {
        for (int x = 0; x < t->pw; x++) {
            const premul c = pixel(fit, (x - shift + w) % w, y, 1.0F);
            uint32_t *d = &t->px[(size_t)(top + y) * (size_t)t->pw + (size_t)x];
            if (mask) {
                fade_pixel(d, c.a);
            } else {
                blend(d, c);
            }
        }
    }
    plutovg_surface_destroy(fit);
}
