/**
 * @file motion.c
 * @brief Path of a book from the shelf to its place in front of it.
 */
#include "book.h"
#include <math.h>

/** Soft run from 0 to 1 between two points in time. */
static float ease(float from, float to, float u) {
    const float t = fmaxf(0.0F, fminf(1.0F, (u - from) / (to - from)));
    return t * t * t * (t * (t * 6.0F - 15.0F) + 10.0F);
}

/** Whether a rectangle is a place a book can stand in. */
static bool is_place(const book_rect *r) {
    return isfinite(r->x) && isfinite(r->y) && isfinite(r->w) && isfinite(r->h) && r->w > 0.0F && r->h > 0.0F;
}

bool book_motion(const book_rect *from, const book_rect *to, float hover, book_frame *frames) {
    if (!is_place(from) || !is_place(to) || !isfinite(hover)) {
        return false;
    }
    const float s = from->h / to->h;
    const float across = to->x - from->x - from->w;
    const float depth = BOOK_PERSPECTIVE * (1.0F - 1.0F / s);
    const float height = (from->y + from->h / 2.0F - to->y - to->h / 2.0F) / s;
    const float reach = to->w * 0.55F;
    for (int i = 0; i < BOOK_FRAMES; i++) {
        const float u = (float)i / (float)(BOOK_FRAMES - 1);
        const float pull = 1.0F - powf(1.0F - fminf(1.0F, u / 0.46F), 2.4F);
        const float turn = ease(0.2F, 0.9F, u);
        const float side = ease(0.16F, 0.94F, u);
        book_frame *f = &frames[i];
        f->x = across * side;
        f->y = height * (1.0F - pull) - 9.0F * ease(0.05F, 0.35F, u) * (1.0F - ease(0.7F, 1.0F, u));
        f->z = depth + (reach - depth) * pull - reach * ease(0.42F, 1.0F, u);
        f->scale_y = 1.0F + (hover - 1.0F) * (1.0F - pull);
        f->angle = -90.0F * turn;
        f->shade_front = 0.5F * (1.0F - turn);
        f->shade_spine = 0.5F * turn;
        f->cast_opacity = ease(0.0F, 0.6F, u);
        f->cast_x = (from->x - to->x) * (1.0F - side);
        f->cast_scale = fmaxf(from->w / to->w, turn);
    }
    return true;
}
