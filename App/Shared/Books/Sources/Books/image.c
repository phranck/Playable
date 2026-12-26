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

/** An image ready for reading many pixels. */
typedef struct {
    const uint8_t *px;
    int w, h;
    size_t row; /**< Bytes from one row to the next. */
} view;

/** Looks at an image. */
static view view_of(const plutovg_surface_t *s) {
    return (view){plutovg_surface_get_data(s), plutovg_surface_get_width(s), plutovg_surface_get_height(s),
                  (size_t)plutovg_surface_get_stride(s)};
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

picture *book_picture_open(plutovg_surface_t *surface) {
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

void book_picture_close(picture *p) {
    for (int i = 0; p != NULL && i < p->levels; i++) {
        plutovg_surface_destroy(p->level[i]);
    }
    free(p);
}

float book_picture_ratio(const picture *p) {
    return p != NULL ? (float)plutovg_surface_get_height(p->level[0]) / (float)plutovg_surface_get_width(p->level[0]) : 1.0F;
}

/** Places that are compared along a row, and rows that count around a height, as a share of the picture's height. */
#define UNREST_PLACES 96
#define UNREST_ROWS 5
#define UNREST_REACH 0.02F

float book_picture_unrest(const picture *p, float height) {
    if (p == NULL) {
        return 0.0F;
    }
    const view v = view_of(p->level[0]);
    int sum = 0;
    for (int k = 0; k < UNREST_ROWS; k++) {
        const float share = height + ((float)k / (float)(UNREST_ROWS - 1) - 0.5F) * UNREST_REACH;
        const int y = (int)(fmaxf(0.0F, fminf(1.0F, share)) * (float)(v.h - 1));
        const uint8_t *row = &v.px[(size_t)y * v.row];
        for (int i = 1; i < UNREST_PLACES; i++) {
            const uint8_t *one = &row[(size_t)((i - 1) * (v.w - 1) / (UNREST_PLACES - 1)) * 4U];
            const uint8_t *next = &row[(size_t)(i * (v.w - 1) / (UNREST_PLACES - 1)) * 4U];
            for (int c = 0; c < 3; c++) {
                sum += abs((int)one[c] - (int)next[c]);
            }
        }
    }
    return (float)sum / (float)(UNREST_ROWS * (UNREST_PLACES - 1) * 3 * 255);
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
    const size_t row = (size_t)c.w;
    premul *mid = y1 > y0 ? malloc(row * (size_t)(y1 - y0) * sizeof *mid) : NULL;
    plutovg_surface_t *out = plutovg_surface_create(c.w, c.h);
    if (mid == NULL || out == NULL) {
        free(mid);
        plutovg_surface_destroy(out);
        return NULL;
    }
    const view from = view_of(s);
    float part[MAX_SHARES];
    int first = 0;
    for (int x = 0; x < c.w; x++) {
        const int n = shares(sw, left, ratio, c.x + x, part, &first);
        for (int y = y0; y < y1; y++) {
            const uint8_t *px = &from.px[(size_t)y * from.row + (size_t)first * 4U];
            premul sum = 0.0F;
            for (int i = 0; i < n; i++) {
                sum += part[i] * load(&px[i * 4]);
            }
            mid[(size_t)(y - y0) * row + (size_t)x] = sum;
        }
    }
    for (int y = 0; y < c.h; y++) {
        const int n = shares(sh, top, ratio, c.y + y, part, &first);
        const premul *m = &mid[(size_t)(first - y0) * row];
        uint8_t *d = at(out, 0, y);
        for (size_t x = 0U; x < row; x++) {
            premul sum = 0.0F;
            for (int i = 0; i < n; i++) {
                sum += part[i] * m[(size_t)i * row + x];
            }
            store(&d[x * 4U], sum);
        }
    }
    free(mid);
    return out;
}

/** Blend of the four pixels around a position with an opacity. Outside of the image its edge continues, or it repeats. */
static inline premul between(const view *s, float x, float y, float opacity, bool repeats) {
    const float px = repeats ? x - 0.5F + (x < 0.5F ? (float)s->w : 0.0F) : fmaxf(0.0F, fminf(x - 0.5F, (float)(s->w - 1)));
    const float py = repeats ? y - 0.5F + (y < 0.5F ? (float)s->h : 0.0F) : fmaxf(0.0F, fminf(y - 0.5F, (float)(s->h - 1)));
    const int ix = (int)px < s->w ? (int)px : s->w - 1;
    const int iy = (int)py < s->h ? (int)py : s->h - 1;
    const float fx = px - (float)ix;
    const float fy = py - (float)iy;
    const int nx = ix + 1 < s->w ? ix + 1 : repeats ? 0 : ix;
    const int ny = iy + 1 < s->h ? iy + 1 : repeats ? 0 : iy;
    const uint8_t *upper = &s->px[(size_t)iy * s->row];
    const uint8_t *lower = &s->px[(size_t)ny * s->row];
    const premul up = load(&upper[ix * 4]) + (load(&upper[nx * 4]) - load(&upper[ix * 4])) * fx;
    const premul down = load(&lower[ix * 4]) + (load(&lower[nx * 4]) - load(&lower[ix * 4])) * fx;
    return (up + (down - up) * fy) * opacity;
}

/** Address of a pixel of the target. */
static inline uint32_t *spot(target *t, int x, int y) { return &t->px[(size_t)y * (size_t)t->pw + (size_t)x]; }

void book_fill_image(target *t, const picture *image, book_rect r, float opacity) {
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
        book_pixel_range(out.x - 1.0F, out.w + 2.0F, 1.0F, t->pw, &x0, &x1);
        book_pixel_range(out.y - 1.0F, out.h + 2.0F, 1.0F, t->ph, &y0, &y1);
        const view from = view_of(fit);
        for (int y = y0; y < y1; y++) {
            uint32_t *d = (uint32_t *)(void *)at(layer, 0, y);
            for (int x = x0; x < x1; x++) {
                float u = 0.0F;
                float v = 0.0F;
                plutovg_matrix_map(&back, (float)x + 0.5F, (float)y + 0.5F, &u, &v);
                store(&d[x], between(&from, (u - r.x) / r.w * (float)w, (v - r.y) / r.h * (float)h, opacity, false));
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

/** How much of an image is seen at the middle of a pixel, 0 to 1. */
static inline float share_at(fade f, int pixel, float scale) {
    return fmaxf(0.0F, fminf(1.0F, (((float)pixel + 0.5F) / scale - f.clear) / (f.full - f.clear)));
}

void book_place_image(target *t, const picture *image, book_rect r, float opacity, float clear, float full) {
    // Far to the left of the image, so every column is complete
    book_blend_image(t, image, r, opacity, (fade){r.x - 2.0F, r.x - 1.0F}, (fade){clear, full});
}

/** Share of the pixels at either end of the brightness that become fully dark or fully pale. */
#define TONE_ENDS 0.02F

/** Brightness of a pixel, 0 to 255. A color above its alpha counts as white. */
static inline int brightness(premul c) {
    return (int)fmaxf(0.0F, fminf(255.0F, 0.0722F * c.x + 0.7152F * c.y + 0.2126F * c.z + 0.5F));
}

/** Turns an image into tones between two colors. Clear places become pale, like bare paper. */
static void tone_surface(plutovg_surface_t *s, color dark, color pale) {
    const int w = plutovg_surface_get_width(s);
    const int h = plutovg_surface_get_height(s);
    int counts[256] = {0};
    for (int y = 0; y < h; y++) {
        const uint8_t *px = at(s, 0, y);
        for (int x = 0; x < w; x++) {
            const premul c = load(&px[x * 4]);
            counts[brightness(c + 255.0F - c.w)]++;
        }
    }
    // A pale cover still gets the whole range of tones
    const int spare = (int)(TONE_ENDS * (float)w * (float)h);
    int low = 0;
    int high = 255;
    for (int n = counts[0]; low < 255 && n <= spare; n += counts[low]) {
        low++;
    }
    for (int n = counts[255]; high > 0 && n <= spare; n += counts[high]) {
        high--;
    }
    premul tones[256];
    for (int i = 0; i < 256; i++) {
        const float share = high > low ? fmaxf(0.0F, fminf(1.0F, (float)(i - low) / (float)(high - low))) : (float)i / 255.0F;
        const color c = book_mixed(pale, dark, share);
        tones[i] = (premul){255.0F * c.b, 255.0F * c.g, 255.0F * c.r, 255.0F};
    }
    for (int y = 0; y < h; y++) {
        uint8_t *px = at(s, 0, y);
        for (int x = 0; x < w; x++) {
            const premul c = load(&px[x * 4]);
            store(&px[x * 4], tones[brightness(c + 255.0F - c.w)]);
        }
    }
}

/** The part of an image that lies on the target, blended in. With two tones the image is reduced to those. */
static void blend_image(target *t, const picture *image, book_rect r, float opacity, fade across, fade down, const color tones[2]) {
    const int left = (int)ceilf(r.x * t->scale - 0.5F);
    const int top = (int)ceilf(r.y * t->scale - 0.5F);
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    book_pixel_range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    book_pixel_range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    plutovg_surface_t *fit = scaled(image, (int)ceilf((r.x + r.w) * t->scale - 0.5F) - left,
                                    (int)ceilf((r.y + r.h) * t->scale - 0.5F) - top, (cut){x0 - left, y0 - top, x1 - x0, y1 - y0});
    if (fit != NULL && tones != NULL) {
        tone_surface(fit, tones[0], tones[1]);
    }
    for (int y = y0; fit != NULL && y < y1; y++) {
        const float o = opacity * share_at(down, y, t->scale);
        for (int x = x0; x < x1; x++) {
            blend(spot(t, x, y), load(at(fit, x - x0, y - y0)) * (o * share_at(across, x, t->scale)));
        }
    }
    plutovg_surface_destroy(fit);
}

void book_blend_image(target *t, const picture *image, book_rect r, float opacity, fade across, fade down) {
    blend_image(t, image, r, opacity, across, down, NULL);
}

void book_tone_image(target *t, const picture *image, book_rect r, float opacity, fade across, fade down, color dark, color pale) {
    blend_image(t, image, r, opacity, across, down, (const color[]){dark, pale});
}

void book_fill_texture(target *t, const picture *image, book_rect r, book_rect tile) {
    int x0 = 0;
    int x1 = 0;
    int y0 = 0;
    int y1 = 0;
    book_pixel_range(r.x, r.w, t->scale, t->pw, &x0, &x1);
    book_pixel_range(r.y, r.h, t->scale, t->ph, &y0, &y1);
    const view s = view_of(image->level[0]);
    const float w = (float)s.w;
    const float h = (float)s.h;
    for (int y = y0; y < y1; y++) {
        const float v = (((float)y + 0.5F) / t->scale - tile.y) / tile.h;
        for (int x = x0; x < x1; x++) {
            const float u = (((float)x + 0.5F) / t->scale - tile.x) / tile.w;
            blend(spot(t, x, y), between(&s, (u - floorf(u)) * w, (v - floorf(v)) * h, 1.0F, true));
        }
    }
}

void book_edge_strip(target *t, const picture *image, float offset, float width, float height, bool bottom, bool mask) {
    const int w = (int)lroundf(width * t->scale);
    const int h = (int)lroundf(height * t->scale);
    plutovg_surface_t *fit = scaled(image, w, h, (cut){0, 0, w, h});
    const float moved = fmodf(roundf(offset * t->scale), (float)w);
    const int shift = isfinite(moved) ? (int)moved : 0;
    const int top = bottom ? t->ph - h : 0;
    for (int y = 0; fit != NULL && y < h; y++) {
        for (int x = 0; top + y >= 0 && top + y < t->ph && x < t->pw; x++) {
            const premul v = load(at(fit, ((x - shift) % w + w) % w, y));
            uint32_t *d = spot(t, x, top + y);
            if (mask) {
                store(d, load(d) * (v.w / 255.0F));
            } else {
                blend(d, v);
            }
        }
    }
    plutovg_surface_destroy(fit);
}
