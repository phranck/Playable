/**
 * @file shapes.c
 * @brief Outlines a picture on a front can be cut to.
 */
#include "shapes.h"
#include <math.h>

/** Distance of the control points that turn a cubic curve into a quarter of an ellipse. */
#define ROUND 0.5522847F

/** Corners as shares of width and height: upper left, upper right, lower right, lower left. */
static const struct {
    float x[4], y[4];
} CORNERS[] = {
    [OVAL] = {{0.5F, 0.5F, 0.5F, 0.5F}, {0.5F, 0.5F, 0.5F, 0.5F}},
    [ARCH] = {{0.5F, 0.5F, 0.0F, 0.0F}, {0.4717F, 0.4717F, 0.0F, 0.0F}},
    [LEAF] = {{0.0F, 0.5F, 0.0F, 0.5F}, {0.0F, 0.5F, 0.0F, 0.5F}},
    [TONGUE] = {{0.0F, 0.5F, 0.5F, 0.0F}, {0.0F, 0.5F, 0.5F, 0.0F}},
    [PEBBLE] = {{0.46F, 0.54F, 0.58F, 0.42F}, {0.52F, 0.44F, 0.56F, 0.48F}},
};

/** Corner points as shares of the rectangle. */
static const struct {
    int count;
    float p[20][2];
} POLYGONS[] = {
    [SLANT] = {4, {{0, 0}, {1, 0}, {1, 0.8F}, {0, 1}}},
    [STEPS] = {10, {{0, 0}, {1, 0}, {1, 0.75F}, {0.9375F, 0.75F}, {0.9375F, 0.875F}, {0.8125F, 0.875F}, {0.8125F, 0.9375F},
                    {0.6875F, 0.9375F}, {0.6875F, 1}, {0, 1}}},
    [STEPPED] = {20, {{0.16F, 0}, {0.84F, 0}, {0.84F, 0.08F}, {0.92F, 0.08F}, {0.92F, 0.16F}, {1, 0.16F}, {1, 0.84F},
                      {0.92F, 0.84F}, {0.92F, 0.92F}, {0.84F, 0.92F}, {0.84F, 1}, {0.16F, 1}, {0.16F, 0.92F}, {0.08F, 0.92F},
                      {0.08F, 0.84F}, {0, 0.84F}, {0, 0.16F}, {0.08F, 0.16F}, {0.08F, 0.08F}, {0.16F, 0.08F}}},
};

/** One round corner: from the point a over the corner c to the point b. */
static void corner(plutovg_canvas_t *v, float ax, float ay, float cx, float cy, float bx, float by) {
    plutovg_canvas_line_to(v, ax, ay);
    plutovg_canvas_cubic_to(v, ax + (cx - ax) * ROUND, ay + (cy - ay) * ROUND, bx + (cx - bx) * ROUND, by + (cy - by) * ROUND, bx, by);
}

/** A rectangle with different corners. */
static void rounded(plutovg_canvas_t *v, book_rect r, const float x[4], const float y[4]) {
    const float right = r.x + r.w;
    const float foot = r.y + r.h;
    plutovg_canvas_move_to(v, r.x + x[0], r.y);
    corner(v, right - x[1], r.y, right, r.y, right, r.y + y[1]);
    corner(v, right, foot - y[2], right, foot, right - x[2], foot);
    corner(v, r.x + x[3], foot, r.x, foot, r.x, foot - y[3]);
    corner(v, r.x, r.y + y[0], r.x, r.y, r.x + x[0], r.y);
    plutovg_canvas_close_path(v);
}

/** The edge of a stamp: half circles cut into straight sides. */
static void stamp(plutovg_canvas_t *v, book_rect r) {
    const float hole = 3.4F;
    const float k = hole * ROUND;
    const int count = (int)fmaxf(2.0F, roundf(r.w / 10.0F));
    const float pitch = r.w / (float)count;
    const float ways[4][2] = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}};
    plutovg_canvas_move_to(v, r.x + hole, r.y);
    for (int side = 0; side < 4; side++) {
        const float dx = ways[side][0];
        const float dy = ways[side][1];
        const float x = side == 1 || side == 2 ? r.x + r.w : r.x;
        const float y = side >= 2 ? r.y + r.h : r.y;
        for (int i = 1; i < count; i++) {
            // Center of the hole; inwards is the direction of travel turned to the right
            const float cx = x + dx * pitch * (float)i;
            const float cy = y + dy * pitch * (float)i;
            const float tipx = cx - dy * hole;
            const float tipy = cy + dx * hole;
            plutovg_canvas_line_to(v, cx - dx * hole, cy - dy * hole);
            plutovg_canvas_cubic_to(v, cx - dx * hole - dy * k, cy - dy * hole + dx * k, tipx - dx * k, tipy - dy * k, tipx, tipy);
            plutovg_canvas_cubic_to(v, tipx + dx * k, tipy + dy * k, cx + dx * hole - dy * k, cy + dy * hole + dx * k, cx + dx * hole, cy + dy * hole);
        }
        // The corner carries a quarter of a hole
        const float ex = x + dx * r.w;
        const float ey = y + dy * r.w;
        plutovg_canvas_line_to(v, ex - dx * hole, ey - dy * hole);
        plutovg_canvas_cubic_to(v, ex - dx * hole - dy * k, ey - dy * hole + dx * k, ex - dy * hole - dx * k, ey + dx * hole - dy * k,
                                ex - dy * hole, ey + dx * hole);
    }
    plutovg_canvas_close_path(v);
}

void book_shape_path(target *t, shape k, book_rect r, float radius, float grow) {
    const book_rect o = book_grown(r, grow);
    if (k == BOX) {
        const float round = radius > 0.0F ? fminf(radius, fminf(r.w, r.h) / 2.0F) + grow : 0.0F;
        plutovg_canvas_round_rect(t->canvas, o.x, o.y, o.w, o.h, round, round);
    } else if (k == STAMP) {
        stamp(t->canvas, o);
    } else if (k >= SLANT) {
        for (int i = 0; i < POLYGONS[k].count; i++) {
            (i == 0 ? plutovg_canvas_move_to : plutovg_canvas_line_to)(t->canvas, o.x + POLYGONS[k].p[i][0] * o.w,
                                                                       o.y + POLYGONS[k].p[i][1] * o.h);
        }
        plutovg_canvas_close_path(t->canvas);
    } else {
        float x[4];
        float y[4];
        for (int i = 0; i < 4; i++) {
            const bool round = CORNERS[k].x[i] > 0.0F;
            x[i] = round ? CORNERS[k].x[i] * r.w + grow : 0.0F;
            y[i] = round ? CORNERS[k].y[i] * r.h + grow : 0.0F;
        }
        rounded(t->canvas, o, x, y);
    }
}
