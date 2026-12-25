/**
 * @file sheet.c
 * @brief Pen and random values of the drawn bindings, and the way their sheet fills a book.
 */
#include "sheet.h"
#include <math.h>

double book_any(sheet *s, double low, double high) {
    s->z = (s->z ^ s->z >> 11U) * 2654435761U;
    return low + (high - low) * (double)((s->z >> 8U) % 10000U) / 10000.0;
}

int book_any_int(sheet *s, int low, int high) { return (int)floor(book_any(s, (double)low, (double)high + 0.9999)); }

void book_print_area(sheet *s, int path, double opacity, color c) {
    plutovg_canvas_set_rgba(s->t->canvas, c.r, c.g, c.b, (float)opacity);
    plutovg_canvas_fill_path(s->t->canvas, s->path[path]);
    plutovg_path_reset(s->path[path]);
}

void book_print_line(sheet *s, int path, double opacity, double width, color c) {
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

void book_paint_drawing(target *t, const design *d, bool front) {
    static const plan plans[] = {
        {book_film_strip, true, false, PLAIN, false},     {book_staves, false, false, PLAIN, false},
        {book_blueprint, false, false, PLAIN, true},      {book_contours, false, false, PLAIN, true},
        {book_star_chart, false, false, PLAIN, true},     {book_newspaper, false, false, PLAIN, false},
        {book_circuit, false, false, PLAIN, true},        {book_herringbone, false, false, RIBBED, false},
        {book_art_deco, true, true, PLAIN, false},        {book_triangles, false, false, PLAIN, false},
        {book_pixels, false, false, PLAIN, true},         {book_playing_field, true, false, PLAIN, true},
        {book_racing_stripes, false, false, PLAIN, true}, {book_vines, false, false, PLAIN, false},
        {book_tiles, false, false, PLAIN, true},          {book_thread_sewn, true, true, WOVEN, false},
        {book_halftone, false, false, PLAIN, true},       {book_mountains, false, false, PLAIN, false},
        {book_file_folder, false, true, WOVEN, false},    {book_skyline, false, false, PLAIN, false},
        {book_airmail, true, false, PLAIN, false},        {book_confetti, false, false, PLAIN, true},
    };
    const plan *p = &plans[d->binding - FILM_STRIP];
    const bool folded = front && p->folded;
    sheet s = {.t = t, .d = d, .w = folded ? 366.0 : front ? 400.0 : 60.0, .h = front ? 560.0 : 480.0, .front = front,
               .z = book_number(d->info->id, "-muster"), .path = {NULL}};
    bool ok = true;
    for (int i = 0; i < SHEET_PATHS; i++) {
        s.path[i] = plutovg_path_create();
        ok = ok && s.path[i] != NULL;
    }
    book_paint_grain(t, p->grain);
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
        const stop fade[] = {{0.48F * t->h, book_faded(d->ground, 0.0F)}, {0.64F * t->h, book_faded(d->ground, 0.66F)}};
        book_ramp(t, book_whole(t), 180.0F, fade, COUNT(fade));
    } else if (front && d->binding == SKYLINE) {
        book_fill(t, book_whole(t), book_faded(d->ground, 0.4F));
    }
}
