/**
 * @file drawings-lines.c
 * @brief The drawn bindings 21 to 31: film, music, plans, maps, print.
 */
#include "exact.h"
#include "sheet.h"
#include <math.h>

/** Film with its perforation. */
void film_strip(sheet *s) {
    const double b = s->front ? 34.0 : 11.0;
    const double h = s->front ? any(s, 9.0, 13.0) : any(s, 4.0, 6.0);
    const double t = h * any(s, 1.7, 2.1);
    for (int side = 0; side < 2; side++) {
        const double x = side == 0 ? 0.0 : s->w - b;
        box(s->path[0], x, 0.0, b, s->h);
        for (double y = t * 0.3; y < s->h; y += t) {
            box(s->path[1], x + b * 0.26, y, b * 0.48, h);
        }
    }
    print_area(s, 0, 0.55, dark(255));
    print_area(s, 1, 0.8, s->d->ink);
}

/** Staves with notes. */
void staves(sheet *s) {
    const double a = s->front ? any(s, 12.0, 34.0) : 0.0;
    const double g = s->front ? any(s, 9.0, 13.0) : any(s, 6.0, 8.0);
    const double w = any(s, 0.008, 0.014);
    const double q = any(s, 0.0, 6.0);
    if (!s->front) {
        for (int i = -2; i < 3; i++) {
            segment(s->path[0], 30.0 + i * g, 0.0, 30.0 + i * g, s->h);
        }
        print_line(s, 0, 0.2, 1.0, s->d->ink);
        for (double y = any(s, 10.0, 30.0); y < s->h; y += any(s, 26.0, 54.0)) {
            const double x = 30.0 + any_int(s, -4, 4) * g / 2.0;
            circle(s->path[1], x, y, g * 0.46);
            segment(s->path[2], x, y + g * 0.42, x + g * 3.0, y + g * 0.42);
        }
        print_area(s, 1, 0.2, s->d->ink);
        print_line(s, 2, 0.2, 1.2, s->d->ink);
        return;
    }
    static const double heights[] = {0.16, 0.5, 0.84};
    for (int k = 0; k < COUNT(heights); k++) {
        const double m = s->h * heights[k];
        for (int i = -2; i < 3; i++) {
            for (int j = 0; j < 42; j++) {
                const double x = j * 10.0;
                (j == 0 ? move : line)(s->path[0], x, m + a * sine(x * w + q + m) + i * g);
            }
        }
        print_line(s, 0, 0.2, 1.0, s->d->ink);
        for (double x = any(s, 50.0, 80.0); x < s->w - 10.0; x += any(s, 30.0, 64.0)) {
            const double v = m + a * sine(x * w + q + m) + any_int(s, -4, 4) * g / 2.0;
            circle(s->path[1], x, v, g * 0.46);
            segment(s->path[2], x + g * 0.42, v, x + g * 0.42, v - g * 3.1);
        }
        print_area(s, 1, 0.26, s->d->ink);
        print_line(s, 2, 0.26, 1.4, s->d->ink);
    }
}

/** Graph paper with a construction. */
void blueprint(sheet *s) {
    const double t = s->front ? any(s, 9.0, 13.0) : any(s, 7.0, 10.0);
    const double start = any(s, 0.0, t);
    const int m = any_int(s, 4, 6);
    for (int k = 0; k < 2; k++) {
        const double g = k == 0 ? t : t * m;
        for (double x = start; x < s->w; x += g) {
            segment(s->path[0], x, 0.0, x, s->h);
        }
        for (double y = start; y < s->h; y += g) {
            segment(s->path[0], 0.0, y, s->w, y);
        }
        print_line(s, 0, k == 0 ? 0.1 : 0.24, 0.8, s->d->ink);
    }
    const double x = s->front ? s->w * any(s, 0.6, 0.8) : 30.0;
    const double y = s->front ? s->h * any(s, 0.72, 0.84) : s->h * 0.74;
    const double q = s->front ? any(s, 60.0, 100.0) : any(s, 14.0, 20.0);
    circle(s->path[0], x, y, q);
    circle(s->path[0], x, y, q * 0.62);
    segment(s->path[0], x - q * 1.25, y, x + q * 1.25, y);
    segment(s->path[0], x, y - q * 1.25, x, y + q * 1.25);
    print_line(s, 0, 0.36, 1.0, s->d->ink);
    circle(s->path[0], x, y, q * 0.82);
    plutovg_canvas_set_dash(s->t->canvas, 0.0F, (const float[]){6.0F, 4.0F}, 2);
    print_line(s, 0, 0.3, 1.0, s->d->ink);
    plutovg_canvas_set_dash(s->t->canvas, 0.0F, NULL, 0);
}

/** Contour lines around one or two summits. */
void contours(sheet *s) {
    double x[2] = {0.0, 0.0};
    double y[2] = {0.0, 0.0};
    if (s->front) {
        x[0] = s->w * any(s, 0.55, 0.95);
        y[0] = s->h * any(s, 0.15, 0.4);
        x[1] = s->w * any(s, 0.05, 0.4);
        y[1] = s->h * any(s, 0.75, 1.0);
    } else {
        x[0] = any(s, 5.0, 55.0);
        y[0] = s->h * any(s, 0.3, 0.7);
    }
    for (int k = 0; k < (s->front ? 2 : 1); k++) {
        const double step = s->front ? any(s, 11.0, 16.0) : any(s, 8.0, 11.0);
        const double a0 = any(s, 0.1, 0.24);
        const double a1 = any(s, 0.08, 0.18);
        const double a2 = any(s, 0.03, 0.09);
        const double q0 = any(s, 0.0, 6.0);
        const double q1 = any(s, 0.0, 6.0);
        const double q2 = any(s, 0.0, 6.0);
        for (int i = 1; i <= (s->front ? 15 : 26); i++) {
            plutovg_path_t *p = s->path[i % 4 == 0 ? 1 : 0];
            for (int j = 0; j <= 60; j++) {
                const double w = j * PI / 30.0;
                const double l = i * step * (1.0 + a0 * sine(w + q0 + i * 0.05) + a1 * sine(2.0 * w + q1 + i * 0.08) +
                                             a2 * sine(3.0 * w + q2 - i * 0.1));
                (j == 0 ? move : line)(p, x[k] + l * cosine(w), y[k] + l * sine(w) * (s->front ? 0.85 : 1.5));
            }
        }
        print_line(s, 0, 0.17, 1.0, s->d->ink);
        print_line(s, 1, 0.32, 1.4, s->d->ink);
    }
}

/** A chart of stars with one constellation. */
void star_chart(sheet *s) {
    const double x = s->w * any(s, 0.2, 0.8);
    const double y = s->front ? s->h * any(s, 0.25, 0.45) : s->h * any(s, 0.2, 0.6);
    const double g = s->front ? any(s, 46.0, 62.0) : any(s, 30.0, 44.0);
    for (int i = 1; i < 9; i++) {
        circle(s->path[0], x, y, i * g);
    }
    for (int i = 0; i < 12; i++) {
        const double co = cosine(i * PI / 6.0);
        const double si = sine(i * PI / 6.0);
        segment(s->path[0], x + g * co, y + g * si, x + 800.0 * co, y + 800.0 * si);
    }
    print_line(s, 0, 0.13, 0.8, s->d->ink);
    for (int i = 0; i < (s->front ? 150 : 46); i++) {
        const bool bright = any(s, 0.0, 1.0) > 0.86;
        const double px = any(s, 0.0, s->w);
        const double py = any(s, 0.0, s->h);
        circle(s->path[bright ? 1 : 0], px, py, bright ? any(s, 1.6, 2.6) : any(s, 0.5, 1.2));
    }
    print_area(s, 0, 0.5, s->d->ink);
    print_area(s, 1, 0.6, s->d->ink);
    const int n = any_int(s, 5, 7);
    for (int i = 0; i < n; i++) {
        const double px = s->front ? 70.0 + i * (300.0 / n) + any(s, -14.0, 14.0) : any(s, 12.0, 48.0);
        const double py = s->front ? s->h * 0.8 + any(s, -62.0, 62.0) : s->h * 0.36 + i * (s->h * 0.42 / n) + any(s, -8.0, 8.0);
        (i == 0 ? move : line)(s->path[0], px, py);
        circle(s->path[1], px, py, s->front ? 3.4 : 2.2);
    }
    print_line(s, 0, 0.36, 1.0, s->d->ink);
    print_area(s, 1, 0.7, s->d->ink);
}

/** Columns of a newspaper, too small to read. */
void newspaper(sheet *s) {
    const double g = s->front ? any(s, 6.0, 8.0) : any(s, 5.0, 6.0);
    const int n = s->front ? any_int(s, 3, 5) : 1;
    const double left = s->front ? 48.0 : 8.0;
    const double b = (s->w - left - (s->front ? 22.0 : 8.0) + 12.0) / n;
    for (int k = 0; k < n; k++) {
        for (double y = s->front ? 26.0 : 44.0; y < s->h - 20.0; y += g) {
            if (any(s, 0.0, 1.0) > 0.07) {
                const double length = any(s, 0.0, 1.0) > 0.88 ? any(s, 0.3, 0.8) : 1.0;
                segment(s->path[0], left + k * b, y, left + k * b + (b - 12.0) * length, y);
            }
        }
    }
    print_line(s, 0, 0.11, s->front ? 2.2 : 1.6, s->d->ink);
    if (!s->front) {
        segment(s->path[0], 0.0, 18.0, s->w, 18.0);
        print_line(s, 0, 0.75, any_int(s, 3, 6), s->d->ink);
        segment(s->path[0], 0.0, 25.0, s->w, 25.0);
        segment(s->path[0], 0.0, 29.0, s->w, 29.0);
        print_line(s, 0, 0.7, 1.0, s->d->ink);
    }
}

/** Conductors of a circuit board. */
void circuit(sheet *s) {
    const double g = s->front ? any(s, 12.0, 17.0) : any(s, 7.0, 9.0);
    for (double x = s->front ? 44.0 : 5.0; x < s->w; x += g) {
        const bool up = any(s, 0.0, 1.0) > 0.35;
        const double foot = up ? s->h : 0.0;
        const double k = up ? -1.0 : 1.0;
        const double l = any(s, 0.12, 0.44) * s->h;
        const double q = any_int(s, -2, 2) * g;
        const double y = foot + k * l;
        const double v = y + k * fabs(q) + k * any(s, 10.0, 90.0);
        if (any(s, 0.0, 1.0) < 0.16) {
            continue;
        }
        segment(s->path[0], x, foot, x, y);
        line(s->path[0], x + q, y + k * fabs(q));
        line(s->path[0], x + q, v);
        circle(s->path[1], x + q, v + k * g * 0.26, g * 0.26);
        if (any(s, 0.0, 1.0) > 0.7) {
            circle(s->path[2], x + q, v + k * g * 0.26, g * 0.26);
        }
    }
    print_line(s, 0, 0.24, s->front ? 2.0 : 1.5, s->d->ink);
    print_line(s, 1, 0.42, s->front ? 2.0 : 1.5, s->d->ink);
    print_area(s, 2, 0.5, s->d->ink);
}

/** Herringbone cloth. */
void herringbone(sheet *s) {
    const double w = s->front ? any(s, 20.0, 40.0) : any(s, 12.0, 20.0);
    const double h = w * any(s, 0.7, 1.1);
    const double t = s->front ? any(s, 8.0, 14.0) : any(s, 6.0, 9.0);
    // From right to left, because PlutoVG searches every row of pixels from the left
    for (int c = (int)ceil(s->w / w); c >= 0; c--) {
        for (double y = -h; y < s->h + h; y += t) {
            const double u = c % 2 == 1 ? y : y + h;
            const double v = c % 2 == 1 ? y + h : y;
            move(s->path[0], c * w, u);
            line(s->path[0], c * w + w, v);
            line(s->path[0], c * w + w, v + t * 0.5);
            line(s->path[0], c * w, u + t * 0.5);
            close(s->path[0]);
        }
        segment(s->path[1], c * w, 0.0, c * w, s->h);
    }
    print_area(s, 0, 0.15, s->d->ink);
    print_line(s, 1, 0.16, 0.8, s->d->ink);
}

/** Stepped frames and a fan of the twenties. */
void art_deco(sheet *s) {
    const int m = s->front ? any_int(s, 3, 5) : any_int(s, 2, 4);
    const double g = s->front ? any(s, 5.0, 7.0) : 4.0;
    if (!s->front) {
        for (int i = 0; i < m + 2; i++) {
            const double up = 10.0 + i * g * 1.6;
            const double down = 410.0 - i * g * 1.6;
            segment(s->path[0], 0.0, up, 30.0, up + 14.0);
            line(s->path[0], 60.0, up);
            segment(s->path[0], 0.0, down, 30.0, down - 14.0);
            line(s->path[0], 60.0, down);
        }
        print_line(s, 0, 0.62, 1.3, s->d->ink);
        for (int i = 0; i < m; i++) {
            segment(s->path[0], 4.0 + i * 4.0, 0.0, 4.0 + i * 4.0, s->h);
            segment(s->path[0], 56.0 - i * 4.0, 0.0, 56.0 - i * 4.0, s->h);
        }
        print_line(s, 0, 0.24, 1.0, s->d->ink);
        return;
    }
    const double step = any(s, 16.0, 26.0);
    for (int i = 0; i < m; i++) {
        const double a = i * g;
        const double c = step + a * 0.4;
        const double l = 2.0 + a;
        const double r = s->w - 10.0 - a;
        const double t = 10.0 + a;
        const double b = s->h - 10.0 - a;
        const double corners[][2] = {
            {l + 2.0 * c, t}, {r - 2.0 * c, t}, {r - 2.0 * c, t + c}, {r - c, t + c}, {r - c, t + 2.0 * c}, {r, t + 2.0 * c},
            {r, b - 2.0 * c}, {r - c, b - 2.0 * c}, {r - c, b - c}, {r - 2.0 * c, b - c}, {r - 2.0 * c, b}, {l + 2.0 * c, b},
            {l + 2.0 * c, b - c}, {l + c, b - c}, {l + c, b - 2.0 * c}, {l, b - 2.0 * c}, {l, t + 2.0 * c}, {l + c, t + 2.0 * c},
            {l + c, t + c}, {l + 2.0 * c, t + c}};
        for (int k = 0; k < COUNT(corners); k++) {
            (k == 0 ? move : line)(s->path[0], corners[k][0], corners[k][1]);
        }
        close(s->path[0]);
    }
    print_line(s, 0, 0.6, 1.2, s->d->ink);
    const int n = any_int(s, 9, 15);
    for (int i = 0; i <= n; i++) {
        const double co = cosine(PI * i / n);
        const double si = sine(PI * i / n);
        segment(s->path[0], 184.0 + 40.0 * co, s->h - 24.0 - 40.0 * si, 184.0 + 330.0 * co, s->h - 24.0 - 330.0 * si);
    }
    print_line(s, 0, 0.12, 1.4, s->d->ink);
}

/** Triangles in three strengths. */
void triangles(sheet *s) {
    const double a = s->front ? any(s, 46.0, 80.0) : any(s, 20.0, 32.0);
    const double h = a * any(s, 0.7, 0.95);
    for (int j = 0; j * h < s->h; j++) {
        for (int i = -1; i * a / 2.0 < s->w + a; i++) {
            const int q = any_int(s, 0, 5);
            if (q < 3) {
                const bool down = (i + j) % 2 != 0;
                const double x = i * a / 2.0;
                const double base = down ? j * h : j * h + h;
                move(s->path[q], x, base);
                line(s->path[q], x + a, base);
                line(s->path[q], x + a / 2.0, down ? j * h + h : j * h);
                close(s->path[q]);
            }
        }
    }
    print_area(s, 0, 0.07, s->d->ink);
    print_area(s, 1, 0.14, s->d->ink);
    print_area(s, 2, 0.23, s->d->ink);
}

/** Pixels gathering towards the foot. */
void pixels(sheet *s) {
    const double a = s->w / (s->front ? any_int(s, 16, 26) : any_int(s, 5, 8));
    for (double y = 0.0; y < s->h; y += a) {
        for (double x = 0.0; x < s->w; x += a) {
            const double k = s->front ? x / s->w * 0.5 + y / s->h * 0.5 : y / s->h;
            if (any(s, 0.0, 1.0) < (s->front ? 0.08 + 0.62 * (k * k) : 0.06 + 0.7 * (k * k))) {
                box(s->path[any_int(s, 0, 2)], x, y, a + 0.1, a + 0.1);
            }
        }
    }
    print_area(s, 0, 0.1, s->d->ink);
    print_area(s, 1, 0.2, s->d->ink);
    print_area(s, 2, 0.34, s->d->ink);
}
