/**
 * @file sheet.h
 * @brief The fixed sheet on which the drawn bindings 21 to 42 are laid out, whatever the size of the book.
 *
 * Every drawing takes its random values in a fixed order. That order must never change, or books would look different.
 */
#ifndef SHEET_H
#define SHEET_H

#include "bindings.h"

/** Number of paths one drawing collects at the same time. */
#define SHEET_PATHS 4

/** A sheet of 400 by 560 for the front, 366 wide where the drawing starts at the fold, or 60 by 480 for the spine. */
typedef struct {
    target *t;
    const design *d;
    double w, h;
    bool front;
    uint32_t z;                        /**< State of the random values. */
    plutovg_path_t *path[SHEET_PATHS]; /**< Areas or lines waiting to be printed. */
} sheet;

/** One drawing. */
typedef void drawing(sheet *s);

/** Next random value between two limits. */
double book_any(sheet *s, double low, double high);
/** Next random whole number between two limits. */
int book_any_int(sheet *s, int low, int high);

/** Starts a line. */
static inline void move(plutovg_path_t *p, double x, double y) { plutovg_path_move_to(p, (float)x, (float)y); }

/** Continues a line. */
static inline void line(plutovg_path_t *p, double x, double y) { plutovg_path_line_to(p, (float)x, (float)y); }

/** Closes an area. */
static inline void close(plutovg_path_t *p) { plutovg_path_close(p); }

/** Adds a line between two points. */
static inline void segment(plutovg_path_t *p, double x, double y, double u, double v) {
    move(p, x, y);
    line(p, u, v);
}

/** Adds a rectangle. */
static inline void box(plutovg_path_t *p, double x, double y, double w, double h) {
    plutovg_path_add_rect(p, (float)x, (float)y, (float)w, (float)h);
}

/** Adds a circle. */
static inline void circle(plutovg_path_t *p, double x, double y, double r) {
    plutovg_path_add_circle(p, (float)x, (float)y, (float)r);
}

/** Continues with a curve; control point and end count from the current point. */
static inline void bend(plutovg_path_t *p, double cx, double cy, double x, double y) {
    float px = 0.0F;
    float py = 0.0F;
    plutovg_path_get_current_point(p, &px, &py);
    plutovg_path_quad_to(p, px + (float)cx, py + (float)cy, px + (float)x, py + (float)y);
}

/** Adds a quarter of a circle around a center, on its own. */
static inline void quarter(plutovg_path_t *p, double x, double y, double cx, double cy, double u, double v) {
    const double k = 0.5522847;
    move(p, x, y);
    plutovg_path_cubic_to(p, (float)(x + k * (u - cx)), (float)(y + k * (v - cy)), (float)(u + k * (x - cx)),
                          (float)(v + k * (y - cy)), (float)u, (float)v);
}

/** Prints a path as an area and empties it. */
void book_print_area(sheet *s, int path, double opacity, color c);
/** Prints a path as a line and empties it. */
void book_print_line(sheet *s, int path, double opacity, double width, color c);

/* The drawings, in the order of their numbers. */
drawing book_film_strip, book_staves, book_blueprint, book_contours, book_star_chart, book_newspaper;
drawing book_circuit, book_herringbone, book_art_deco, book_triangles, book_pixels, book_playing_field;
drawing book_racing_stripes, book_vines, book_tiles, book_thread_sewn, book_halftone, book_mountains;
drawing book_file_folder, book_skyline, book_airmail, book_confetti;

#endif
