/**
 * @file image.c
 * @brief Covers and textures: reducing, placing, repeating.
 */
#include "draw.h"
#include <math.h>
#include <stdlib.h>

/** Enough halvings for the largest accepted image. */
#define MAX_LEVELS 16
/** Most source pixels one target pixel can gather along one axis. */
#define MAX_SHARES 16

struct picture {
    plutovg_surface_t *level[MAX_LEVELS]; /**< The image, then half of it, a quarter and so on. */
    int levels;
};

/** A part of an image in pixels. */
typedef struct {
    int x, y, w, h;
} cut;

/** Address of a pixel. */
static uint8_t *at(const plutovg_surface_t *s, int x, int y) {
    return &plutovg_surface_get_data(s)[(size_t)y * (size_t)plutovg_surface_get_stride(s) + (size_t)x * 4U];
}

/** The same image with half the width and height. */
static plutovg_surface_t *halved(const plutovg_surface_t *s) {
    const int w = plutovg_surface_get_width(s) / 2;
    const int h = plutovg_surface_get_height(s) / 2;
    plutovg_surface_t *out = plutovg_surface_create(w, h);
    for (int y = 0; out != NULL && y < h; y++) {
        const uint8_t *a = at(s, 0, 2 * y);
        const uint8_t *b = at(s, 0, 2 * y + 1);
        uint8_t *d = at(out, 0, y);
        for (int x = 0; x < w; x++) {
            for (int k = 0; k < 4; k++) {
                const int i = x * 8 + k;
                d[x * 4 + k] = (uint8_t)((a[i] + a[i + 4] + b[i] + b[i + 4] + 2) / 4);
            }
        }
    }
    return out;
}

picture *picture_open(plutovg_surface_t *surface) {
    picture *p = surface != NULL ? calloc(1U, sizeof *p) : NULL;
    if (p == NULL) {
        plutovg_surface_destroy(surface);
        return NULL;
    }
    while (surface != NULL) {
        p->level[p->levels++] = surface;
        const bool small = plutovg_surface_get_width(surface) < 2 || plutovg_surface_get_height(surface) < 2;
        surface = small || p->levels == MAX_LEVELS ? NULL : halved(surface);
    }
    return p;
}

void picture_close(picture *p) {
    for (int i = 0; p != NULL && i < p->levels; i++) {
        plutovg_surface_destroy(p->level[i]);
    }
    free(p);
}

float picture_ratio(const picture *p) {
    return p != NULL ? (float)plutovg_surface_get_height(p->level[0]) / (float)plutovg_surface_get_width(p->level[0]) : 1.0F;
}

/** Shares every source pixel has in one target pixel along one axis. */
static int shares(int source, float start, float ratio, int to, float *out, int *first) {
    const float reach = fmaxf(ratio, 1.0F);
    const float center = start + ((float)to + 0.5F) * ratio - 0.5F;
    const int from = (int)fmaxf(0.0F, ceilf(center - reach));
    float sum = 0.0F;
    int n = 0;
    *first = from < source ? from : source - 1;
    for (int i = *first; i < source && (float)i <= center + reach && n < MAX_SHARES; i++) {
        out[n] = fmaxf(0.0F, 1.0F - fabsf((float)i - center) / reach);
        sum += out[n];
        n++;
    }
    for (int i = 0; i < n; i++) {
        out[i] = sum > 0.0F ? out[i] / sum : 1.0F / (float)n;
    }
    return n;
}

/** Area-averaged copy of an image that covers w by h pixels; only a part of it is computed. NULL when memory runs out. */
static plutovg_surface_t *scaled(const picture *p, int w, int h, cut c) {
    if (p == NULL || w < 1 || h < 1 || c.w < 1 || c.h < 1) {
        return NULL;
    }
    const plutovg_surface_t *s = p->level[0];
    float ratio = 0.0F;
    for (int i = 0; i < p->levels; i++) {
        s = p->level[i];
        ratio = fminf((float)plutovg_surface_get_width(s) / (float)w, (float)plutovg_surface_get_height(s) / (float)h);
        if (ratio < 4.0F) {
            break;
        }
    }
    const int sw = plutovg_surface_get_width(s);
    const int sh = plutovg_surface_get_height(s);
    const float left = ((float)sw - ratio * (float)w) / 2.0F;
    const float top = ((float)sh - ratio * (float)h) / 2.0F;
    // Only the rows the part needs are reduced to its width
    const int y0 = (int)fmaxf(0.0F, floorf(top + (float)c.y * ratio - ratio - 2.0F));
    const int y1 = (int)fminf((float)sh, ceilf(top + (float)(c.y + c.h) * ratio + ratio + 2.0F));
    const int row = c.w * 4;
    float *mid = y1 > y0 ? malloc((size_t)row * (size_t)(y1 - y0) * sizeof *mid) : NULL;
    plutovg_surface_t *out = plutovg_surface_create(c.w, c.h);
    if (mid == NULL || out == NULL) {
        free(mid);
        plutovg_surface_destroy(out);
        return NULL;
    }
    float part[MAX_SHARES];
    int first = 0;
    for (int x = 0; x < c.w; x++) {
        const int n = shares(sw, left, ratio, c.x + x, part, &first);
        for (int y = y0; y < y1; y++) {
            const uint8_t *px = at(s, first, y);
            float *d = &mid[(size_t)(y - y0) * (size_t)row + (size_t)x * 4U];
            for (int k = 0; k < 4; k++) {
                float sum = 0.0F;
                for (int i = 0; i < n; i++) {
                    sum += part[i] * (float)px[i * 4 + k];
                }
                d[k] = sum;
            }
        }
    }
    for (int y = 0; y < c.h; y++) {
        const int n = shares(sh, top, ratio, c.y + y, part, &first);
        const float *m = &mid[(size_t)(first - y0) * (size_t)row];
        uint8_t *d = at(out, 0, y);
        for (int x = 0; x < row; x++) {
            float sum = 0.5F;
            for (int i = 0; i < n; i++) {
                sum += part[i] * m[i * row + x];
            }
            d[x] = (uint8_t)fminf(sum, 255.0F);
        }
    }
    free(mid);
    return out;
}

/** Blend of the four pixels around a position with an opacity. Outside of the image its edge continues, or it repeats. */
static uint32_t between(const plutovg_surface_t *s, float x, float y, float opacity, bool repeats) {
    const int w = plutovg_surface_get_width(s);
    const int h = plutovg_surface_get_height(s);
    const float px = repeats ? x - 0.5F + (x < 0.5F ? (float)w : 0.0F) : fmaxf(0.0F, fminf(x - 0.5F, (float)(w - 1)));
    const float py = repeats ? y - 0.5F + (y < 0.5F ? (float)h : 0.0F) : fmaxf(0.0F, fminf(y - 0.5F, (float)(h - 1)));
    const int ix = (int)px < w ? (int)px : w - 1;
    const int iy = (int)py < h ? (int)py : h - 1;
    const float fx = px - (float)ix;
    const float fy = py - (float)iy;
    const int nx = ix + 1 < w ? ix + 1 : repeats ? 0 : ix;
    const int ny = iy + 1 < h ? iy + 1 : repeats ? 0 : iy;
    const uint8_t *a = at(s, ix, iy);
    const uint8_t *b = at(s, nx, iy);
    const uint8_t *c = at(s, ix, ny);
    const uint8_t *d = at(s, nx, ny);
    uint32_t v = 0U;
    for (int k = 3; k >= 0; k--) {
        const float up = (float)a[k] + ((float)b[k] - (float)a[k]) * fx;
        const float down = (float)c[k] + ((float)d[k] - (float)c[k]) * fx;
        v = v << 8U | (uint32_t)((up + (down - up) * fy) * opacity + 0.5F);
    }
    return v;
}

/** Puts a premultiplied pixel, weakened by an opacity, over a pixel of the target. */
static void put(target *t, int x, int y, uint32_t v, float opacity) {
    blend(&t->px[(size_t)y * (size_t)t->pw + (size_t)x], (float)((v >> 16U) & 255U) * opacity,
          (float)((v >> 8U) & 255U) * opacity, (float)(v & 255U) * opacity, (float)(v >> 24U) * opacity);
}

/** Reads a pixel. */
static uint32_t pixel(const plutovg_surface_t *s, int x, int y) {
    const uint8_t *p = at(s, x, y);
    return (uint32_t)p[3] << 24U | (uint32_t)p[2] << 16U | (uint32_t)p[1] << 8U | (uint32_t)p[0];
}

void fill_image(target *t, const picture *image, book_rect r, float opacity) {
    const int w = (int)ceilf(r.w * t->scale);
    const int h = (int)ceilf(r.h * t->scale);
    plutovg_surface_t *fit = scaled(image, w, h, (cut){0, 0, w, h});
    plutovg_surface_t *layer = plutovg_surface_create(t->pw, t->ph);
    plutovg_matrix_t m;
    plutovg_matrix_t back;
    plutovg_canvas_get_matrix(t->canvas, &m);
    if (fit != NULL && layer != NULL && plutovg_matrix_invert(&m, &back)) {
        // PlutoVG picks single pixels when an image is turned, so the turned image is computed here
        const plutovg_rect_t box = {r.x, r.y, r.w, r.h};
        plutovg_rect_t out;
        int x0 = 0;
        int x1 = 0;
        int y0 = 0;
        int y1 = 0;
        plutovg_matrix_map_rect(&m, &box, &out);
        pixel_range(out.x - 1.0F, out.w + 2.0F, 1.0F, t->pw, &x0, &x1);
        pixel_range(out.y - 1.0F, out.h + 2.0F, 1.0F, t->ph, &y0, &y1);
        for (int y = y0; y < y1; y++) {
            uint32_t *d = (uint32_t *)(void *)at(layer, 0, y);
            for (int x = x0; x < x1; x++) {
                float u = 0.0F;
                float v = 0.0F;
                plutovg_matrix_map(&back, (float)x + 0.5F, (float)y + 0.5F, &u, &v);
                d[x] = between(fit, (u - r.x) / r.w * (float)w, (v - r.y) / r.h * (float)h, opacity, false);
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

void place_image(target *t, const picture *image, book_rect r, float opacity, float clear, float full) {
    const int left = (int)ceilf(r.x * t->scale - 0.5F);
    const int top = (int)ceilf(r.y * t->scale - 0.5F);
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    pixel_range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    pixel_range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    plutovg_surface_t *fit = scaled(image, (int)ceilf((r.x + r.w) * t->scale - 0.5F) - left,
                                    (int)ceilf((r.y + r.h) * t->scale - 0.5F) - top, (cut){x0 - left, y0 - top, x1 - x0, y1 - y0});
    for (int y = y0; fit != NULL && y < y1; y++) {
        const float along = (((float)y + 0.5F) / t->scale - clear) / (full - clear);
        const float o = opacity * fmaxf(0.0F, fminf(1.0F, along));
        for (int x = x0; x < x1; x++) {
            put(t, x, y, pixel(fit, x - x0, y - y0), o);
        }
    }
    plutovg_surface_destroy(fit);
}

void fill_texture(target *t, const picture *image, book_rect r, book_rect tile) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    pixel_range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    pixel_range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    const plutovg_surface_t *s = image->level[0];
    const float w = (float)plutovg_surface_get_width(s);
    const float h = (float)plutovg_surface_get_height(s);
    for (int y = y0; y < y1; y++) {
        const float v = (((float)y + 0.5F) / t->scale - tile.y) / tile.h;
        for (int x = x0; x < x1; x++) {
            const float u = (((float)x + 0.5F) / t->scale - tile.x) / tile.w;
            put(t, x, y, between(s, (u - floorf(u)) * w, (v - floorf(v)) * h, 1.0F, true), 1.0F);
        }
    }
}

/** Scales a pixel of the target by an alpha of 0 to 255. */
static void fade_pixel(uint32_t *d, uint32_t alpha) {
    const float k = (float)alpha / 255.0F;
    uint32_t v = 0U;
    for (uint32_t shift = 0U; shift < 32U; shift += 8U) {
        v |= (uint32_t)((float)((*d >> shift) & 255U) * k + 0.5F) << shift;
    }
    *d = v;
}

void edge_strip(target *t, const picture *image, float offset, float width, float height, bool bottom, bool mask) {
    const int w = (int)lroundf(width * t->scale);
    const int h = (int)lroundf(height * t->scale);
    plutovg_surface_t *fit = scaled(image, w, h, (cut){0, 0, w, h});
    const int shift = (int)fmodf(roundf(offset * t->scale), (float)w);
    const int top = bottom ? t->ph - h : 0;
    for (int y = 0; fit != NULL && y < h; y++) {
        for (int x = 0; top + y >= 0 && top + y < t->ph && x < t->pw; x++) {
            const uint32_t v = pixel(fit, ((x - shift) % w + w) % w, y);
            if (mask) {
                fade_pixel(&t->px[(size_t)(top + y) * (size_t)t->pw + (size_t)x], v >> 24U);
            } else {
                put(t, x, top + y, v, 1.0F);
            }
        }
    }
    plutovg_surface_destroy(fit);
}
