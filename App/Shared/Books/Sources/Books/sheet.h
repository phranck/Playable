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
double any(sheet *s, double low, double high);
/** Next random whole number between two limits. */
int any_int(sheet *s, int low, int high);

/** Starts a line. */
void move(plutovg_path_t *p, double x, double y);
/** Continues a line. */
void line(plutovg_path_t *p, double x, double y);
/** Closes an area. */
void close(plutovg_path_t *p);
/** Adds a line between two points. */
void segment(plutovg_path_t *p, double x, double y, double u, double v);
/** Adds a rectangle. */
void box(plutovg_path_t *p, double x, double y, double w, double h);
/** Adds a circle. */
void circle(plutovg_path_t *p, double x, double y, double r);
/** Continues with a curve; control point and end count from the current point. */
void bend(plutovg_path_t *p, double cx, double cy, double x, double y);
/** Adds a quarter of a circle around a center, on its own. */
void quarter(plutovg_path_t *p, double x, double y, double cx, double cy, double u, double v);

/** Prints a path as an area and empties it. */
void print_area(sheet *s, int path, double opacity, color c);
/** Prints a path as a line and empties it. */
void print_line(sheet *s, int path, double opacity, double width, color c);

/* The drawings, in the order of their numbers. */
drawing film_strip, staves, blueprint, contours, star_chart, newspaper, circuit, herringbone, art_deco, triangles, pixels;
drawing playing_field, racing_stripes, vines, tiles, thread_sewn, halftone, mountains, file_folder, skyline, airmail, confetti;

#endif
