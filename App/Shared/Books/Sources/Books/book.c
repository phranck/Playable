/**
 * @file book.c
 * @brief Puts the parts of a book together: material, decoration, lettering, picture, light and wear.
 */
#include "bindings.h"
#include <math.h>
#include <string.h>

/** Opacity of the picture on the spine, which looks printed that way. */
#define PRINTED 0.94F
/** Room between the lettering of a button and its ends, and between two buttons. */
#define BUTTON_PADDING 18.0F
#define BUTTON_GAP 8.0F
/** Size of the note behind the title, its distance from the title and the least room it needs. */
#define NOTE_SIZE 14.5F
#define NOTE_GAP 16.0F
#define NOTE_ROOM 48.0F
/** Longest note in bytes. */
#define NOTE_BYTES 200
/** Size of the title of a live book. */
#define LIVE_SIZE 27.0F
/** Height the spines were designed for, height of the sheet their drawings are made on, and room between drawing and title. */
#define DESIGNED_HEIGHT 560.0F
#define SHEET_HEIGHT 480.0F
#define TITLE_GAP 4.0F

/** Collects everything about a book, its words included. */
static design prepare(const book_info *book) {
    design d = describe(book);
    text_clean(asset_font(d.face), book->title, d.title, sizeof d.title);
    text_clean(asset_font(BOOK_ASSET_TEXT), book->text, d.text, sizeof d.text);
    return d;
}

/** Removes what is broken out of the upper and lower edge. */
static void break_edges(target *t, float wear) {
    edge_strip(t, asset_picture(BOOK_ASSET_EDGE_TOP), wear, 360.0F, 8.0F, false, true);
    edge_strip(t, asset_picture(BOOK_ASSET_EDGE_BOTTOM), wear * 1.7F, 360.0F, 8.0F, true, true);
}

/**
 * Upper end of the title. Drawings grow with the height of the spine, so above the height the bindings were
 * designed for the title moves out of the way of those that would hide it.
 */
static float title_top(const design *d, float height) {
    const float end = d->binding == NEWSPAPER ? 30.0F : d->binding == RACING_STRIPES ? 50.0F : d->binding == FILE_FOLDER ? 35.0F : 0.0F;
    return height > DESIGNED_HEIGHT ? fmaxf(d->title_top, end * height / SHEET_HEIGHT + TITLE_GAP) : d->title_top;
}

/** Title and note along the spine with their label. What is too long ends in an ellipsis, a note without room is left out. */
static void spine_title(target *t, const design *d, float foot) {
    const float size = fminf(d->info->live ? LIVE_SIZE : d->size, 0.66F * t->w);
    const bool on_label = d->binding == TITLE_PLATE || d->binding == MARBLED || d->binding == THREAD_SEWN;
    const float around = d->binding == TITLE_PLATE ? d->q[3] : d->binding == MARBLED ? 10.0F : on_label ? 9.0F : 0.0F;
    const float top = title_top(d, t->h);
    const float room = t->h - t->w - 16.0F - top - foot - d->info->controls - 2.0F * around;
    const lettering l = {asset_font(d->face), size, d->spacing};
    if (room < size || d->title[0] == '\0') {
        return;
    }
    const float title = text_line_width(&l, d->title, room);
    const float rest = room - title - NOTE_GAP;
    const book_asset note_face = d->binding == LEATHER ? d->face : BOOK_ASSET_TEXT;
    const lettering small = {asset_font(note_face), fminf(NOTE_SIZE, size), 0.0F};
    char note[NOTE_BYTES] = "";
    if (d->info->note != NULL && rest >= NOTE_ROOM) {
        text_clean(small.face, d->info->note, note, sizeof note);
    }
    const float w = note[0] != '\0' ? title + NOTE_GAP + text_line_width(&small, note, rest) : title;
    if (on_label) {
        const float wide = d->binding == MARBLED ? size : size + 4.0F;
        const book_rect r = {(t->w - wide) / 2.0F, top, wide, w + 2.0F * around};
        const float radius = d->binding == TITLE_PLATE ? fminf(d->q[5], wide / 2.0F) : 0.0F;
        if (d->binding != MARBLED) {
            fill_round(t, grown(r, 1.0F), radius > 0.0F ? radius + 1.0F : 0.0F, dark(51));
        }
        fill_round(t, r, radius, rgb(d->label, 1.0F));
        if (d->binding == TITLE_PLATE) {
            frame(t, grown(r, -3.0F), fmaxf(0.0F, radius - 3.0F), 1.0F, (line_style)(int)d->q[4], rgb(d->label_ink, 0.55F));
        }
    }
    plutovg_canvas_save(t->canvas);
    turn(t, t->w / 2.0F, top + around + w / 2.0F, reads_up(d->info) ? -90.0F : 90.0F);
    const float x = (t->w - w) / 2.0F;
    const float y = top + around + (w - size) / 2.0F;
    const color ink = d->binding == TITLE_PLATE || d->binding == THREAD_SEWN ? rgb(d->label_ink, 1.0F) : d->ink;
    text_line(t, &l, size, d->title, room, x, y);
    pour(t, ink);
    if (note[0] != '\0') {
        text_line(t, &small, size, note, rest, x + title + NOTE_GAP, y);
        pour(t, faded(ink, 0.82F));
    }
    plutovg_canvas_restore(t->canvas);
}

/** Side length of the medallion on a leather spine. */
static float medal_side(float width) { return fminf(34.0F, 0.72F * width); }

float book_spine_foot(const book_info *book, float width) {
    const design d = describe(book);
    return spine_foot(&d) + (d.binding == LEATHER ? medal_side(width) : width);
}

/** The picture at the foot of the spine. On leather it is a tooled medallion. */
static void spine_picture(target *t, const design *d, float foot) {
    const float w = t->w;
    if (d->binding != LEATHER) {
        const float top = t->h - foot - w;
        place_image(t, cover_picture(), (book_rect){0.0F, top, w, w}, PRINTED, top, top + 0.16F * w);
        return;
    }
    const float side = medal_side(w);
    const book_rect r = {(w - side) / 2.0F, t->h - foot - side, side, side};
    const float radius = medal_radius(d, side);
    fill_round(t, grown(r, 1.0F), radius > 0.0F ? radius + 1.0F : 0.0F, faded(d->foil, 0.72F * PRINTED));
    fill_round(t, r, radius, d->ground);
    plutovg_canvas_round_rect(t->canvas, r.x, r.y, r.w, r.h, radius, radius);
    fill_image(t, cover_picture(), r, PRINTED);
}

/** Light on the slightly curved spine. It lies above lettering and picture, so both look printed. */
static void spine_light(target *t, const design *d) {
    const float w = t->w;
    paint_grain(t, d->grain);
    const stop curve[] = {{0.0F, dark(77)},      {0.06F * w, dark(18)}, {0.13F * w, light(20)}, {0.34F * w, light(33)},
                          {0.58F * w, light(8)}, {0.74F * w, dark(0)},  {0.94F * w, dark(36)},  {w, dark(77)}};
    ramp(t, whole(t), 90.0F, curve, COUNT(curve));
    const stop ends[] = {{0.0F, dark(46)}, {6.0F, dark(0)}, {t->h - 6.0F, dark(0)}, {t->h, dark(46)}};
    ramp(t, whole(t), 180.0F, ends, COUNT(ends));
}

/** Hinge and light of the front, above its material. */
static void front_light(target *t, const design *d) {
    const float slope = linear_length(whole(t), 118.0F);
    paint_grain(t, d->grain);
    const stop sheen[] = {{0.0F, light(26)}, {0.4F * slope, light(0)}, {slope, dark(20)}};
    ramp(t, whole(t), 118.0F, sheen, COUNT(sheen));
    const stop edges[] = {{0.0F, light(56)}, {3.0F, light(0)}, {t->h - 4.0F, dark(0)}, {t->h, dark(64)}};
    ramp(t, whole(t), 180.0F, edges, COUNT(edges));
    const stop far[] = {{0.0F, dark(71)}, {2.0F, light(46)}, {5.0F, light(0)}};
    ramp(t, whole(t), 270.0F, far, COUNT(far));
    const stop hinge[] = {{0.0F, dark(77)},  {4.0F, light(43)}, {9.0F, light(13)},  {14.0F, dark(0)}, {17.0F, dark(20)},
                          {21.0F, dark(82)}, {24.0F, dark(26)}, {27.0F, light(56)}, {34.0F, light(0)}};
    ramp(t, whole(t), 90.0F, hinge, COUNT(hinge));
}

bool book_paint_spine(const book_info *book, float width, float height, float scale, uint8_t *pixels) {
    target t;
    if (!is_ready(book) || !target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const design d = prepare(book);
    const float foot = spine_foot(&d);
    fill(&t, whole(&t), d.ground);
    paint_ground(&t, &d, false);
    spine_title(&t, &d, foot);
    spine_picture(&t, &d, foot);
    spine_light(&t, &d);
    edge_strip(&t, asset_picture(BOOK_ASSET_WEAR_BOTTOM), book->wear * 1.7F, 360.0F, 20.0F, true, false);
    edge_strip(&t, asset_picture(BOOK_ASSET_WEAR_TOP), book->wear, 360.0F, 20.0F, false, false);
    break_edges(&t, book->wear);
    target_close(&t);
    return true;
}

bool book_paint_front(const book_info *book, float width, float height, float scale, float actions_height,
                      book_layout *layout, uint8_t *pixels) {
    target t;
    if (!is_ready(book) || !(actions_height >= 0.0F && actions_height <= height) ||
        !target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const design d = prepare(book);
    const arrangement a = arrange(&d, width, height, actions_height);
    fill(&t, whole(&t), d.ground);
    paint_ground(&t, &d, true);
    paint_words_and_picture(&t, &d, &a);
    front_light(&t, &d);
    break_edges(&t, book->wear);
    if (layout != NULL) {
        layout->text = a.text;
        layout->text_height = a.text_full;
        layout->actions = (book_rect){a.area.x, a.actions_y, a.area.w, actions_height};
        layout->centered = is_centered(&d) ? 1.0F : 0.0F;
        layout->close = close_area(&d, width, height);
    }
    target_close(&t);
    return true;
}

bool book_paint_text(const book_info *book, float width, float height, float scale, uint8_t *pixels) {
    target t;
    if (!is_ready(book) || !target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const design d = prepare(book);
    const lettering l = text_lettering();
    (void)text_block(&t, &l, TEXT_LINE, d.text, whole(&t), is_centered(&d), TEXT_LINES);
    pour(&t, d.binding == PAPER_BAND ? rgb(d.label_ink, 1.0F) : d.ink);
    target_close(&t);
    return true;
}

bool book_place_buttons(const book_layout *layout, const char *const *labels, int count, book_button *buttons) {
    const lettering l = {asset_font(BOOK_BUTTON_FONT), BOOK_BUTTON_TEXT, 0.0F};
    if (l.face == NULL) {
        return false;
    }
    // Whole points keep every host from rounding in its own way. Rounding down lifts the lettering to its optical middle.
    const float baseline = floorf((BOOK_BUTTON_HEIGHT + text_capital(&l)) / 2.0F);
    float x = 0.0F;
    for (int i = 0; i < count; i++) {
        float w[2];
        for (int k = 0; k < 2; k++) {
            const char *name = labels[i * 2 + k];
            w[k] = text_width(&l, name, strlen(name));
        }
        const float width = ceilf(fmaxf(w[0], w[1])) + 2.0F * BUTTON_PADDING;
        buttons[i].box = (book_rect){x, roundf(layout->actions.y), width, BOOK_BUTTON_HEIGHT};
        buttons[i].baseline = baseline;
        for (int k = 0; k < 2; k++) {
            buttons[i].text_x[k] = roundf(width - w[k]) / 2.0F;
        }
        x += width + BUTTON_GAP;
    }
    const float room = layout->centered > 0.0F ? (layout->actions.w - (x - BUTTON_GAP)) / 2.0F : 0.0F;
    const float start = roundf(layout->actions.x + room);
    for (int i = 0; i < count; i++) {
        buttons[i].box.x += start;
    }
    return true;
}

void book_text_colors(const book_info *book, uint32_t *ground, uint32_t *ink) {
    const design d = describe(book);
    const bool on_paper = d.binding == PAPER_BAND;
    *ground = on_paper ? d.label : book->color;
    *ink = on_paper ? d.label_ink : book->ink;
}

uint32_t book_button_color(const book_info *book, bool filled, book_button_state state) {
    static const float shares[2][3] = {{0.13F, 0.22F, 0.32F}, {1.0F, 0.90F, 0.78F}};
    const float k = shares[filled ? 1 : 0][state];
    uint32_t ground = 0U;
    uint32_t ink = 0U;
    uint32_t mixture = 0U;
    book_text_colors(book, &ground, &ink);
    for (uint32_t shift = 0U; shift < 24U; shift += 8U) {
        const float a = (float)((ink >> shift) & 255U);
        const float b = (float)((ground >> shift) & 255U);
        mixture |= (uint32_t)(b + (a - b) * k + 0.5F) << shift;
    }
    return mixture;
}
