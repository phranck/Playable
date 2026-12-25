/**
 * @file exact.c
 * @brief Power series, short because every argument is first brought close to 0.
 */
#include "exact.h"
#include <math.h>

/** Sine of a small angle. */
static double small_sine(double x) {
    const double s = x * x;
    return x * (1.0 - s / 6.0 * (1.0 - s / 20.0 * (1.0 - s / 42.0 * (1.0 - s / 72.0 * (1.0 - s / 110.0 * (1.0 - s / 156.0))))));
}

/** Cosine of a small angle. */
static double small_cosine(double x) {
    const double s = x * x;
    return 1.0 - s / 2.0 * (1.0 - s / 12.0 * (1.0 - s / 30.0 * (1.0 - s / 56.0 * (1.0 - s / 90.0 * (1.0 - s / 132.0)))));
}

/** Sine of an angle moved on by a number of right angles. */
static double turned_sine(double x, int turns) {
    const double quarter = floor(x / (PI / 2.0) + 0.5);
    const double rest = x - quarter * (PI / 2.0);
    const int side = ((int)fmod(quarter, 4.0) + turns + 4) % 4;
    const double v = side % 2 == 0 ? small_sine(rest) : small_cosine(rest);
    return side < 2 ? v : -v;
}

double book_sine(double x) { return turned_sine(x, 0); }

double book_cosine(double x) { return turned_sine(x, 1); }

double book_angle_of(double y, double x) {
    const double ax = fabs(x);
    const double ay = fabs(y);
    if (ax + ay <= 0.0) {
        return 0.0;
    }
    const double low = fmin(ax, ay) / fmax(ax, ay);
    // Halving the angle twice brings it below 12 degrees
    const double half = low / (1.0 + sqrt(1.0 + low * low));
    const double t = half / (1.0 + sqrt(1.0 + half * half));
    const double s = t * t;
    double a = 0.0;
    for (int i = 15; i > 0; i -= 2) {
        a = 1.0 / (double)i - s * a;
    }
    a *= 4.0 * t;
    a = ay > ax ? PI / 2.0 - a : a;
    a = x < 0.0 ? PI - a : a;
    return y < 0.0 ? -a : a;
}

double book_decay(double x) {
    if (!(x > -40.0)) {
        return 0.0;
    }
    const double r = x / 64.0;
    double e = 1.0;
    for (int i = 9; i > 0; i--) {
        e = 1.0 + r / (double)i * e;
    }
    for (int i = 0; i < 6; i++) {
        e *= e;
    }
    return e;
}

double book_power_0_8(double x) {
    if (!(x > 0.0)) {
        return 0.0;
    }
    double root = 1.0;
    for (int i = 0; i < 40; i++) {
        const double q = root * root * root * root;
        root -= (root * q - x) / (5.0 * q);
    }
    return root * root * root * root;
}
