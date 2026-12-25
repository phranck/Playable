/**
 * @file sheet.c
 * @brief Pen and random values of the drawn bindings, and the way their sheet fills a book.
 */
#include "sheet.h"
#include <math.h>

double any(sheet *s, double low, double high) {
    s->z = (s->z ^ s->z >> 11U) * 2654435761U;
    return low + (high - low) * (double)((s->z >> 8U) % 10000U) / 10000.0;
}

int any_int(sheet *s, int low, int high) { return (int)floor(any(s, (double)low, (double)high + 0.9999)); }

void move(plutovg_path_t *p, double x, double y) { plutovg_path_move_to(p, (float)x, (float)y); }

void line(plutovg_path_t *p, double x, double y) { plutovg_path_line_to(p, (float)x, (float)y); }

void close(plutovg_path_t *p) { plutovg_path_close(p); }

void segment(plutovg_path_t *p, double x, double y, double u, double v) {
    move(p, x, y);
    line(p, u, v);
}

void box(plutovg_path_t *p, double x, double y, double w, double h) {
    plutovg_path_add_rect(p, (float)x, (float)y, (float)w, (float)h);
}

void circle(plutovg_path_t *p, double x, double y, double r) { plutovg_path_add_circle(p, (float)x, (float)y, (float)r); }

void bend(plutovg_path_t *p, double cx, double cy, double x, double y) {
    float px = 0.0F;
    float py = 0.0F;
    plutovg_path_get_current_point(p, &px, &py);
    plutovg_path_quad_to(p, px + (float)cx, py + (float)cy, px + (float)x, py + (float)y);
}

void quarter(plutovg_path_t *p, double x, double y, double cx, double cy, double u, double v) {
    const double k = 0.5522847;
    move(p, x, y);
    plutovg_path_cubic_to(p, (float)(x + k * (u - cx)), (float)(y + k * (v - cy)), (float)(u + k * (x - cx)),
                          (float)(v + k * (y - cy)), (float)u, (float)v);
}

void print_area(sheet *s, int path, double opacity, color c) {
    plutovg_canvas_set_rgba(s->t->canvas, c.r, c.g, c.b, (float)opacity);
    plutovg_canvas_fill_path(s->t->canvas, s->path[path]);
    plutovg_path_reset(s->path[path]);
}

void print_line(sheet *s, int path, double opacity, double width, color c) {
    plutovg_canvas_set_rgba(s->t->canvas, c.r, c.g, c.b, (float)opacity);
    plutovg_canvas_set_line_width(s->t->canvas, (float)width);
    plutovg_canvas_stroke_path(s->t->canvas, s->path[path]);
    plutovg_path_reset(s->path[path]);
}

/** What is special about a drawing. */
typedef struct {
    drawing *draw;
    bool folded;      /**< The front starts at the fold. */
    bool stretched;   /**< The sheet takes the proportions of the book instead of being cut. */
    material grain;
    bool quiet;       /**< Fades towards the color of the book behind the words. */
} plan;

void paint_drawing(target *t, const design *d, bool front) {
    static const plan plans[] = {
        {film_strip, true, false, PLAIN, false},     {staves, false, false, PLAIN, false},
        {blueprint, false, false, PLAIN, true},      {contours, false, false, PLAIN, true},
        {star_chart, false, false, PLAIN, true},     {newspaper, false, false, PLAIN, false},
        {circuit, false, false, PLAIN, true},        {herringbone, false, false, RIBBED, false},
        {art_deco, true, true, PLAIN, false},        {triangles, false, false, PLAIN, false},
        {pixels, false, false, PLAIN, true},         {playing_field, true, false, PLAIN, true},
        {racing_stripes, false, false, PLAIN, true}, {vines, false, false, PLAIN, false},
        {tiles, false, false, PLAIN, true},          {thread_sewn, true, true, WOVEN, false},
        {halftone, false, false, PLAIN, true},       {mountains, false, false, PLAIN, false},
        {file_folder, false, true, WOVEN, false},    {skyline, false, false, PLAIN, false},
        {airmail, true, false, PLAIN, false},        {confetti, false, false, PLAIN, true},
    };
    const plan *p = &plans[d->binding - FILM_STRIP];
    const bool folded = front && p->folded;
    sheet s = {.t = t, .d = d, .w = folded ? 366.0 : front ? 400.0 : 60.0, .h = front ? 560.0 : 480.0, .front = front,
               .z = number(d->info->id, "-muster"), .path = {NULL}};
    bool ok = true;
    for (int i = 0; i < SHEET_PATHS; i++) {
        s.path[i] = plutovg_path_create();
        ok = ok && s.path[i] != NULL;
    }
    paint_grain(t, p->grain);
    if (ok) {
        const float left = folded ? FOLD : 0.0F;
        float x = (t->w - left) / (float)s.w;
        float y = t->h / (float)s.h;
        if (!folded && !p->stretched) {
            x = fmaxf(x, y);
            y = x;
        }
        plutovg_canvas_save(t->canvas);
        if (folded && d->binding != PLAYING_FIELD && d->binding != THREAD_SEWN) {
            plutovg_canvas_clip_rect(t->canvas, FOLD, 0.0F, t->w - FOLD, t->h);
        }
        // Centered, and standing on the foot where the sheet is taller than the book
        plutovg_canvas_translate(t->canvas, left + (t->w - left - x * (float)s.w) / 2.0F, t->h - y * (float)s.h);
        plutovg_canvas_scale(t->canvas, x, y);
        p->draw(&s);
        plutovg_canvas_restore(t->canvas);
    }
    for (int i = 0; i < SHEET_PATHS; i++) {
        plutovg_path_destroy(s.path[i]);
    }
    if (front && p->quiet) {
        const stop fade[] = {{0.48F * t->h, faded(d->ground, 0.0F)}, {0.64F * t->h, faded(d->ground, 0.66F)}};
        ramp(t, whole(t), 180.0F, fade, COUNT(fade));
    } else if (front && d->binding == SKYLINE) {
        fill(t, whole(t), faded(d->ground, 0.4F));
    }
}
