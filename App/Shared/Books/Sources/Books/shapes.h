/**
 * @file shapes.h
 * @brief Outlines a picture on a front can be cut to.
 */
#ifndef SHAPES_H
#define SHAPES_H

#include "draw.h"

/** The outlines. */
typedef enum {
    BOX,      /**< A rectangle whose corners share one radius. */
    OVAL,     /**< An ellipse. */
    ARCH,     /**< Round at the top, straight at the foot. */
    LEAF,     /**< Two round and two straight corners. */
    TONGUE,   /**< Straight on the left, round on the right. */
    PEBBLE,   /**< An uneven round shape. */
    SLANT,    /**< The foot rises to the right. */
    STEPS,    /**< The lower right corner falls apart in steps. */
    STEPPED,  /**< Every corner has steps. */
    STAMP     /**< Perforated like a stamp. */
} shape;

/** Adds an outline to the current path, larger than the rectangle on all sides by a distance. */
void book_shape_path(target *t, shape k, book_rect r, float radius, float grow);

#endif
