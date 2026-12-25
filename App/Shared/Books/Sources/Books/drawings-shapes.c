/**
 * @file drawings-shapes.c
 * @brief The drawn bindings 32 to 42: sport, plants, paper, landscapes.
 */
#include "exact.h"
#include "sheet.h"
#include <math.h>

/** A playing field seen from above. */
void book_playing_field(sheet *s) {
    const int n = s->front ? book_any_int(s, 8, 14) : book_any_int(s, 8, 12);
    const double h = s->h / n;
    for (int i = 0; i < n; i += 2) {
        box(s->path[0], -60.0, i * h, s->w + 60.0, h);
    }
    book_print_area(s, 0, 0.08, s->d->ink);
    const double p = book_any(s, 0.34, 0.5);
    plutovg_path_t *l = s->path[0];
    if (!s->front) {
        const double y = s->h * book_any(s, 0.6, 0.72);
        const double r = book_any(s, 17.0, 24.0);
        segment(l, 6.0, 0.0, 6.0, s->h);
        segment(l, 54.0, 0.0, 54.0, s->h);
        segment(l, 6.0, y, 54.0, y);
        circle(l, 30.0, y, r);
        segment(l, 6.0, 12.0, 54.0, 12.0);
        book_print_line(s, 0, p, 1.6, s->d->ink);
        circle(l, 30.0, y, 2.4);
        book_print_area(s, 0, p, s->d->ink);
        return;
    }
    const double right = s->w - 16.0;
    const double m = (10.0 + right) / 2.0;
    const double y = s->h * 0.36;
    const double foot = s->h - 16.0;
    const double r = book_any(s, 66.0, 88.0);
    const double b = book_any(s, 90.0, 120.0);
    box(l, 10.0, 16.0, right - 10.0, s->h - 32.0);
    segment(l, 10.0, y, right, y);
    circle(l, m, y, r);
    box(l, m - b, foot - b * 0.8, 2.0 * b, b * 0.8);
    box(l, m - b * 0.45, foot - b * 0.3, b * 0.9, b * 0.3);
    // The arc at the penalty area: chord 0.8, radius 0.5 of its width
    for (int i = 0; i <= 24; i++) {
        const double a = (i / 12.0 - 1.0) * 0.927295218;
        (i == 0 ? move : line)(l, m + b * 0.5 * book_sine(a), foot - b * 0.8 - b * 0.5 * (book_cosine(a) - 0.6));
    }
    book_print_line(s, 0, p, 2.4, s->d->ink);
    circle(l, m, y, 4.0);
    book_print_area(s, 0, p, s->d->ink);
}

/** Two racing stripes. */
void book_racing_stripes(sheet *s) {
    const double b = s->front ? book_any(s, 26.0, 44.0) : book_any(s, 7.0, 13.0);
    const double g = s->front ? book_any(s, 8.0, 14.0) : book_any(s, 3.0, 5.0);
    const double d = s->front ? book_any(s, 3.0, 6.0) : 1.6;
    if (s->front) {
        const double x = s->w * book_any(s, 0.56, 0.72);
        const double out = b + g / 2.0 + d * 2.0;
        box(s->path[0], x - b - g / 2.0, 0.0, b, s->h);
        box(s->path[0], x + g / 2.0, 0.0, b, s->h);
        book_print_area(s, 0, 0.2, s->d->ink);
        segment(s->path[0], x - out, 0.0, x - out, s->h);
        segment(s->path[0], x + out, 0.0, x + out, s->h);
        book_print_line(s, 0, 0.6, d * 0.5, s->d->ink);
        return;
    }
    for (int i = 0; i < 2; i++) {
        const double y = i == 0 ? 14.0 : s->h - 78.0 - 2.0 * b - g;
        box(s->path[0], 0.0, y, s->w, b);
        box(s->path[0], 0.0, y + b + g, s->w, b);
        segment(s->path[1], 0.0, y - 3.5, s->w, y - 3.5);
        segment(s->path[1], 0.0, y + 2.0 * b + g + 3.5, s->w, y + 2.0 * b + g + 3.5);
    }
    book_print_area(s, 0, 0.62, s->d->ink);
    book_print_line(s, 1, 0.62, 1.2, s->d->ink);
}

/** Measures of the vines of one book. */
typedef struct {
    double leaf, gap, swing, wave, belly;
} vine;

/** One vine growing upwards at a distance from the left. */
static void climb(sheet *s, const vine *v, double left, double side) {
    for (int i = 0; i <= 60; i++) {
        const double y = i * s->h / 60.0;
        (i == 0 ? move : line)(s->path[0], left + v->swing * book_sine(y * v->wave + side * 2.0), y);
    }
    book_print_line(s, 0, s->front ? 0.34 : 0.24, s->front ? 2.0 : 1.4, s->d->ink);
    int i = 0;
    for (double y = 8.0; y < s->h + 20.0; y += v->gap, i++) {
        const double u = (i % 2 == 1 ? 1.0 : -1.0) * v->leaf * 0.78;
        const double up = -v->leaf * 0.62;
        const double x = left + v->swing * book_sine(y * v->wave + side * 2.0);
        const double px = -up * v->belly;
        const double py = u * v->belly;
        move(s->path[0], x, y);
        bend(s->path[0], u * 0.4 + px, up * 0.4 + py, u, up);
        bend(s->path[0], -u * 0.6 - px, -up * 0.6 - py, -u, -up);
        close(s->path[0]);
        segment(s->path[1], x, y, x + u * 0.8, y + up * 0.8);
    }
    book_print_area(s, 0, s->front ? 0.2 : 0.14, s->d->ink);
    book_print_line(s, 1, s->front ? 0.24 : 0.16, 0.9, s->d->ink);
}

/** Vines with leaves. */
void book_vines(sheet *s) {
    vine v;
    v.leaf = s->front ? book_any(s, 38.0, 56.0) : book_any(s, 20.0, 27.0);
    v.gap = v.leaf * book_any(s, 0.55, 0.8);
    v.swing = s->front ? book_any(s, 16.0, 30.0) : book_any(s, 3.0, 7.0);
    v.wave = book_any(s, 0.012, 0.02);
    v.belly = book_any(s, 0.2, 0.34);
    if (s->front) {
        climb(s, &v, s->w - 24.0, 1.0);
        climb(s, &v, 64.0, -1.0);
    } else {
        climb(s, &v, 30.0, 1.0);
    }
}

/** Tiles with quarter circles that join into paths. */
void book_tiles(sheet *s) {
    const double a = s->w / (s->front ? book_any_int(s, 6, 9) : book_any_int(s, 2, 3));
    const double q = a / 2.0;
    const double b = a * book_any(s, 0.1, 0.26);
    const bool knots = book_any_int(s, 0, 1) == 1;
    for (double y = 0.0; y < s->h; y += a) {
        for (double x = 0.0; x < s->w - 1.0; x += a) {
            if (book_any(s, 0.0, 1.0) < 0.5) {
                quarter(s->path[0], x + q, y, x, y, x, y + q);
                quarter(s->path[0], x + a, y + q, x + a, y + a, x + q, y + a);
            } else {
                quarter(s->path[0], x + q, y, x + a, y, x + a, y + q);
                quarter(s->path[0], x, y + q, x, y + a, x + q, y + a);
            }
            if (knots) {
                circle(s->path[1], x, y, b * 0.7);
            }
        }
    }
    book_print_line(s, 0, s->front ? 0.18 : 0.14, b, s->d->ink);
    book_print_area(s, 1, s->front ? 0.22 : 0.16, s->d->ink);
}

/** One layer of the thread that holds the pages. */
static void thread(sheet *s, int n, bool doubled, double x, double shift) {
    plutovg_path_t *p = s->path[0];
    for (int i = 0; i < n; i++) {
        const double y = s->h * (0.05 + 0.9 * i / (n - 1)) + shift;
        const double left = s->front ? -60.0 : 0.0;
        segment(p, left + shift, y, (s->front ? x : s->w) + shift, y);
        for (int k = -1; doubled && k < 2; k += 2) {
            segment(p, left + shift, y + k * 9.0, s->front ? shift : s->w + shift, y + k * 9.0);
            if (s->front) {
                line(p, x + shift, y);
            }
        }
    }
    if (s->front) {
        segment(p, x + shift, 0.0, x + shift, s->h);
    }
}

/** Bare thread sewing over fibrous paper. */
void book_thread_sewn(sheet *s) {
    const int n = book_any_int(s, 4, 7);
    const bool doubled = book_any_int(s, 0, 1) == 1;
    const double x = 8.0 + book_any(s, 0.0, 9.0);
    const double w = s->front ? 2.6 : 2.2;
    thread(s, n, doubled, x, 1.2);
    book_print_line(s, 0, 0.3, w + 1.6, book_dark(255));
    thread(s, n, doubled, x, 0.0);
    book_print_line(s, 0, 0.95, w, s->d->ink);
    for (int i = 0; s->front && i < n; i++) {
        circle(s->path[0], x, s->h * (0.05 + 0.9 * i / (n - 1)), 2.6);
    }
    book_print_area(s, 0, 0.6, book_dark(255));
    for (int i = 0; i < (s->front ? 90 : 24); i++) {
        const double px = book_any(s, 0.0, s->w);
        const double py = book_any(s, 0.0, s->h);
        const double t = book_any(s, 8.0, 26.0);
        const double b = book_any(s, 0.0, 6.0);
        const double cx = t * book_cosine(b) * 0.5 + book_any(s, -5.0, 5.0);
        const double cy = t * book_sine(b) * 0.5 + book_any(s, -5.0, 5.0);
        move(s->path[0], px, py);
        bend(s->path[0], cx, cy, t * book_cosine(b), t * book_sine(b));
    }
    book_print_line(s, 0, 0.13, 0.9, s->d->ink);
}

/** Dots of a coarse print, growing towards the foot. */
void book_halftone(sheet *s) {
    const double g = s->front ? book_any(s, 12.0, 20.0) : book_any(s, 7.0, 11.0);
    const double w = s->front ? book_any(s, -0.5, 0.5) : 0.0;
    // From right to left, because PlutoVG searches every row of pixels from the left
    for (int column = (int)ceil(s->w / g); column >= 0; column--) {
        for (int row = 0; row * g * 0.866 < s->h + g; row++) {
            const double x = (column + row % 2 / 2.0) * g;
            const double y = row * g * 0.866;
            const double q = s->front ? ((x - s->w / 2.0) * book_sine(w) + (y - s->h / 2.0) * book_cosine(w)) / s->h + 0.55
                                      : y / s->h;
            if (q > 0.12) {
                circle(s->path[0], x, y, g * 0.56 * book_power_0_8(fmin(1.0, q)));
            }
        }
    }
    book_print_area(s, 0, 0.17, s->d->ink);
}

/** Ranges of mountains, one behind the other. */
void book_mountains(sheet *s) {
    const int n = book_any_int(s, 4, 6);
    if (!s->front) {
        const double x = book_any(s, 18.0, 42.0);
        const double y = s->h * book_any(s, 0.47, 0.52);
        circle(s->path[0], x, y, book_any(s, 9.0, 13.0));
        book_print_area(s, 0, 0.16, s->d->ink);
    }
    for (int i = 0; i < n; i++) {
        const double m = s->front ? s->h * (0.52 + 0.42 * i / n) : s->h * (0.56 + 0.26 * i / n);
        const double a = (s->front ? 46.0 : 20.0) * (1.0 - i * 0.1);
        const double q0 = book_any(s, 0.0, 6.0);
        const double q1 = book_any(s, 0.0, 6.0);
        const double q2 = book_any(s, 0.0, 6.0);
        const double w = s->front ? 1.0 : 4.0;
        for (int k = 0; k <= 50; k++) {
            const double x = k * s->w / 50.0;
            const double wave = 0.6 * book_sine(x * 0.011 * w + q0) + 0.45 * fabs(book_sine(x * 0.021 * w + q1)) +
                                0.14 * book_sine(x * 0.07 * w + q2);
            (k == 0 ? move : line)(s->path[0], x, m - a * wave);
        }
        line(s->path[0], s->w, s->h);
        line(s->path[0], 0.0, s->h);
        close(s->path[0]);
        book_print_area(s, 0, 0.085, s->d->ink);
    }
}

/** A folder for files, closed with a string. */
void book_file_folder(sheet *s) {
    if (s->front) {
        const double y = s->h * book_any(s, 0.42, 0.55);
        box(s->path[0], s->w - 13.0, 0.0, 13.0, s->h);
        book_print_area(s, 0, 0.16, book_dark(255));
        segment(s->path[0], s->w - 13.0, 0.0, s->w - 13.0, s->h);
        book_print_line(s, 0, 0.3, 1.0, s->d->ink);
        const float x = (float)s->w - 36.0F;
        const float top = (float)y;
        const float b = (float)book_any(s, 50.0, 76.0);
        move(s->path[0], (double)x, y);
        plutovg_path_cubic_to(s->path[0], x + 26.0F, top + b * 0.3F, x - 26.0F, top + b * 0.7F, x, top + b);
        plutovg_path_cubic_to(s->path[0], x + 26.0F, top + b * 0.7F, x - 26.0F, top + b * 0.3F, x, top);
        book_print_line(s, 0, 0.9, 1.8, s->d->ink);
        for (int i = 0; i < 2; i++) {
            const double r = i == 0 ? 9.0 : 2.4;
            circle(s->path[0], (double)x, y, r);
            circle(s->path[0], (double)x, y + (double)b, r);
            book_print_area(s, 0, i == 0 ? 0.9 : 0.6, i == 0 ? s->d->ink : book_dark(255));
        }
    } else {
        const double y = s->h * 0.62;
        box(s->path[0], 0.0, 8.0, s->w, book_any_int(s, 14, 20));
        book_print_area(s, 0, 1.0, book_rgb(s->d->label, 1.0F));
        segment(s->path[0], 0.0, 8.0, s->w, 8.0);
        segment(s->path[0], 0.0, 34.0, s->w, 34.0);
        book_print_line(s, 0, 0.3, 1.0, book_dark(255));
        segment(s->path[0], 0.0, y + 60.0, s->w, y + 60.0);
        segment(s->path[0], 0.0, y + 64.0, s->w, y + 64.0);
        book_print_line(s, 0, 0.9, 1.8, s->d->ink);
    }
    for (int i = 0; i < (s->front ? 260 : 60); i++) {
        const double x = book_any(s, 0.0, s->w);
        const double y = book_any(s, 0.0, s->h);
        circle(s->path[0], x, y, book_any(s, 0.4, 1.0));
    }
    book_print_area(s, 0, 0.22, s->d->ink);
}

/** Two rows of houses, the front one with lit windows. */
void book_skyline(sheet *s) {
    for (int row = 0; row < 2; row++) {
        for (double x = s->front ? -10.0 : -6.0; x < s->w;) {
            const double b = s->front ? book_any(s, 34.0, 70.0) : book_any(s, 20.0, 34.0);
            const double share = s->front ? book_any(s, 0.2, 0.42) : book_any(s, 0.22, 0.46);
            const double h = s->h * share * (row == 1 ? 0.72 : 1.0) + (s->front ? 0.0 : 62.0);
            const double y = s->h - h;
            const double a = s->front ? book_any(s, 9.0, 12.0) : 6.0;
            box(s->path[0], x, y, b, h);
            if (book_any(s, 0.0, 1.0) > 0.5) {
                box(s->path[0], x + b * 0.3, y - a, b * 0.4, a);
            }
            if (book_any(s, 0.0, 1.0) > 0.75) {
                box(s->path[0], x + b / 2.0 - 1.0, y - a * 3.0, 2.0, a * 3.0);
            }
            for (double v = y + a; row == 1 && v < s->h - a; v += a * 1.7) {
                for (double u = x + a * 0.7; u < x + b - a * 0.9; u += a * 1.3) {
                    if (book_any(s, 0.0, 1.0) > 0.35) {
                        box(s->path[1], u, v, a * 0.6, a * 0.8);
                    }
                }
            }
            x += b;
            if (book_any(s, 0.0, 1.0) > 0.7) {
                x += book_any(s, 2.0, 8.0);
            }
        }
        book_print_area(s, 0, row == 0 ? 0.09 : 0.13, s->d->ink);
        book_print_area(s, 1, s->front ? 0.22 : 0.2, s->d->ink);
    }
}

/** An airmail envelope with its postmark. */
void book_airmail(sheet *s) {
    const double b = s->front ? book_any(s, 11.0, 15.0) : book_any(s, 10.0, 14.0);
    const double w = s->front ? book_any(s, 16.0, 24.0) : book_any(s, 9.0, 13.0);
    int i = 0;
    for (double x = -b; x < s->w + b; x += w * 1.5, i++) {
        for (int k = 0; k < 2; k++) {
            plutovg_path_t *p = s->path[i % 2 == 1 ? 0 : 1];
            const double foot = k == 0 ? b : s->front ? s->h : s->h - 62.0;
            move(p, x, foot);
            line(p, x + b * 0.8, foot - b);
            line(p, x + b * 0.8 + w, foot - b);
            line(p, x + w, foot);
            close(p);
        }
    }
    i = 1;
    for (double y = -b; s->front && y < s->h; y += w * 1.5, i++) {
        for (int k = 0; k < 2; k++) {
            plutovg_path_t *p = s->path[i % 2 == 1 ? 0 : 1];
            const double x = k == 0 ? 0.0 : s->w - b;
            move(p, x, y + b * 0.8);
            line(p, x + b, y);
            line(p, x + b, y + w);
            line(p, x, y + b * 0.8 + w);
            close(p);
        }
    }
    book_print_area(s, 0, 0.85, s->d->ink);
    book_print_area(s, 1, 0.36, s->d->ink);
    if (s->front) {
        const double x = s->w * book_any(s, 0.62, 0.74);
        const double y = book_any(s, 84.0, 104.0);
        for (int k = 0; k < 5; k++) {
            move(s->path[0], x - 150.0, y - 24.0 + k * 12.0);
            for (int n = 0; n < 5; n++) {
                bend(s->path[0], 18.0, n % 2 == 0 ? -9.0 : 9.0, 36.0, 0.0);
            }
        }
        book_print_line(s, 0, 0.3, 1.3, s->d->ink);
    }
}

/** Confetti: discs, bars, triangles and squiggles. */
void book_confetti(sheet *s) {
    const int n = s->front ? book_any_int(s, 80, 130) : book_any_int(s, 26, 40);
    const double t = s->front ? 1.0 : 0.62;
    for (int i = 0; i < n; i++) {
        const double x = book_any(s, 0.0, s->w);
        const double y = book_any(s, 0.0, s->h);
        const double q = book_any(s, 3.0, 7.0) * t;
        const double w = book_any(s, 0.0, 6.3);
        const double c = book_cosine(w);
        const double u = book_sine(w);
        const int kind = book_any_int(s, 0, 3);
        plutovg_path_t *p = s->path[book_any_int(s, 0, 2)];
        if (kind == 0) {
            circle(p, x, y, q * 0.8);
        } else if (kind == 1) {
            move(p, x, y);
            line(p, x + c * q * 3.0, y + u * q * 3.0);
            line(p, x + c * q * 3.0 - u * q, y + u * q * 3.0 + c * q);
            line(p, x - u * q, y + c * q);
            close(p);
        } else if (kind == 2) {
            for (int k = 0; k < 3; k++) {
                (k == 0 ? move : line)(p, x + q * 1.4 * book_cosine(w + 2.1 * k), y + q * 1.4 * book_sine(w + 2.1 * k));
            }
            close(p);
        } else {
            move(s->path[3], x, y);
            bend(s->path[3], q * 1.5, -q * 2.0, q * 3.0, 0.0);
            bend(s->path[3], q * 1.5, q * 2.0, q * 3.0, 0.0);
        }
    }
    book_print_area(s, 0, 0.16, s->d->ink);
    book_print_area(s, 1, 0.28, s->d->ink);
    book_print_area(s, 2, 0.42, s->d->ink);
    book_print_line(s, 3, 0.36, 2.0 * t, s->d->ink);
}
