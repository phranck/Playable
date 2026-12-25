/**
 * @file exact.h
 * @brief Functions of the math library that round differently from system to system, built from basic arithmetic only.
 *
 * IEEE 754 fixes the result of plus, minus, times, divided and square root, but not of sine or the exponential function.
 * A book has to consist of the same pixels on every Mac and in every browser, so the drawing uses these instead.
 */
#ifndef EXACT_H
#define EXACT_H

/** The number pi. */
#define PI 3.14159265358979323846

/** Sine of an angle in radians. */
double book_sine(double x);
/** Cosine of an angle in radians. */
double book_cosine(double x);
/** Angle of the point x, y in radians, from -pi to pi. */
double book_angle_of(double y, double x);
/** Exponential function for exponents up to 0. */
double book_decay(double x);
/** The fifth root of the fourth power of a share between 0 and 1. */
double book_power_0_8(double x);

#endif
