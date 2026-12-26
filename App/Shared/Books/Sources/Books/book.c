/**
 * @file book.c
 * @brief Puts the parts of a book together: material, decoration, lettering, picture, light and wear.
 */
#include "bindings.h"
#include <float.h>
#include <math.h>
#include <string.h>

/** Opacity of the picture on the spine, which looks printed that way. */
#define PRINTED 0.94F
/** Room between the lettering of a button and its ends, and between two buttons. */
#define BUTTON_PADDING 16.0F
#define BUTTON_GAP 8.0F
/** Size of the note behind the title and its distance from the title. */
#define NOTE_SIZE 14.5F
#define NOTE_GAP 16.0F
/** The least that has to be left for a note that may be shortened, as a multiple of its size. */
#define NOTE_LEAST 5.0F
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
    design d = book_describe(book);
    book_text_clean(book_asset_font(d.face), book->title, d.title, sizeof d.title);
    size_t n = 0U;
    if (book->creator != NULL) {
        // One byte stays free for the line feed
        book_text_clean(book_asset_font(BOOK_ASSET_TEXT), book->creator, d.text, sizeof d.text / 2U);
        n = strlen(d.text);
    }
    if (n > 0U) {
        d.text[n++] = '\n';
    }
    book_text_clean(book_asset_font(BOOK_ASSET_TEXT), book->text, &d.text[n], sizeof d.text - n);
    if (n > 0U && d.text[n] == '\0') {
        d.text[n - 1U] = '\0';
    }
    if (book_cover_picture() == NULL) {
        d.print = BOOK_PRINT_NONE;
    }
    return d;
}

/** Removes what is broken out of the upper and lower edge. */
static void break_edges(target *t, float wear) {
    book_edge_strip(t, book_asset_picture(BOOK_ASSET_EDGE_TOP), wear, 360.0F, 8.0F, false, true);
    book_edge_strip(t, book_asset_picture(BOOK_ASSET_EDGE_BOTTOM), wear * 1.7F, 360.0F, 8.0F, true, true);
}

/**
 * Upper end of the title. Drawings grow with the height of the spine, so above the height the bindings were
 * designed for the title moves out of the way of those that would hide it.
 */
static float title_top(const design *d, float height) {
    const float end = d->binding == NEWSPAPER ? 30.0F : d->binding == RACING_STRIPES ? 50.0F : d->binding == FILE_FOLDER ? 35.0F : 0.0F;
    return height > DESIGNED_HEIGHT ? fmaxf(d->title_top, end * height / SHEET_HEIGHT + TITLE_GAP) : d->title_top;
}

/** Where title and note stand on a spine, and what fits of them. */
typedef struct {
    lettering title, note;
    char text[NOTE_BYTES]; /**< The note, empty where it has no room. */
    float top, around;     /**< Upper end of everything, and the margin of the label. */
    float room;            /**< Greatest length of the title. */
    float title_length, note_length, length;
} title_plan;

/** Measures the lettering of a spine. Returns false where nothing fits. */
static bool plan_title(title_plan *p, const design *d, float width, float height) {
    const float size = fminf(d->info->live ? LIVE_SIZE : d->size, 0.66F * width);
    p->around = d->binding == TITLE_PLATE ? d->q[3] : d->binding == MARBLED ? 10.0F : d->binding == THREAD_SEWN ? 9.0F : 0.0F;
    p->top = title_top(d, height);
    p->room = height - width - 16.0F - p->top - book_foot_height(d) - d->info->controls - d->info->reserve - 2.0F * p->around;
    p->title = (lettering){book_asset_font(d->face), size, d->spacing};
    if (p->room < size || d->title[0] == '\0') {
        return false;
    }
    p->title_length = book_text_line_width(&p->title, d->title, p->room);
    p->note = (lettering){book_asset_font(d->binding == LEATHER ? d->face : BOOK_ASSET_TEXT), fminf(NOTE_SIZE, size), 0.0F};
    p->text[0] = '\0';
    p->length = p->title_length;
    if (d->info->note != NULL) {
        book_text_clean(p->note.face, d->info->note, p->text, sizeof p->text);
    }
    if (p->text[0] != '\0') {
        // Half a note could say something wrong, such as a time without its minutes.
        p->note_length = book_text_line_width(&p->note, p->text, FLT_MAX);
        const float left = p->room + d->info->reserve - p->title_length - NOTE_GAP;
        if (d->info->short_note && p->note_length > left && left >= NOTE_LEAST * p->note.size) {
            p->note_length = book_text_line_width(&p->note, p->text, left);
        }
        if (p->note_length <= left) {
            p->length = p->title_length + NOTE_GAP + p->note_length;
        } else {
            p->text[0] = '\0';
        }
    }
    return true;
}

/** Title and note along the spine with their label. A title that is too long ends in an ellipsis, a note without room is left out or
 * shortened. */
static void spine_title(target *t, const design *d) {
    title_plan p;
    if (!plan_title(&p, d, t->w, t->h)) {
        return;
    }
    const float size = p.title.size, w = p.length;
    if (p.around > 0.0F) {
        const float wide = d->binding == MARBLED ? size : size + 4.0F;
        const book_rect r = {(t->w - wide) / 2.0F, p.top, wide, w + 2.0F * p.around};
        const float radius = d->binding == TITLE_PLATE ? fminf(d->q[5], wide / 2.0F) : 0.0F;
        if (d->binding != MARBLED) {
            book_fill_round(t, book_grown(r, 1.0F), radius > 0.0F ? radius + 1.0F : 0.0F, book_dark(51));
        }
        book_fill_round(t, r, radius, book_rgb(d->label, 1.0F));
        if (d->binding == TITLE_PLATE) {
            book_draw_frame(t, book_grown(r, -3.0F), fmaxf(0.0F, radius - 3.0F), 1.0F, (line_style)(int)d->q[4],
                            book_rgb(d->label_ink, 0.55F));
        }
    }
    plutovg_canvas_save(t->canvas);
    book_turn(t, t->w / 2.0F, p.top + p.around + w / 2.0F, book_reads_up(d->info) ? -90.0F : 90.0F);
    const float x = (t->w - w) / 2.0F;
    const float y = p.top + p.around + (w - size) / 2.0F;
    const color ink = d->binding == TITLE_PLATE || d->binding == THREAD_SEWN ? book_rgb(d->label_ink, 1.0F) : d->ink;
    book_text_line(t, &p.title, size, d->title, p.room, x, y);
    book_pour(t, ink);
    if (p.text[0] != '\0') {
        book_text_line(t, &p.note, size, p.text, p.note_length, x + p.title_length + NOTE_GAP, y);
        book_pour(t, book_faded(ink, d->info->strong_note ? 1.0F : 0.82F));
    }
    plutovg_canvas_restore(t->canvas);
}

float book_spine_title_end(const book_info *book, float width, float height) {
    if (!book_is_ready(book)) {
        return 0.0F;
    }
    const design d = prepare(book);
    title_plan p;
    return plan_title(&p, &d, width, height) ? p.top + p.title_length + 2.0F * p.around : 0.0F;
}

/** Side length of the medallion on a leather spine. */
static float medal_side(float width) { return fminf(34.0F, 0.72F * width); }

float book_spine_foot(const book_info *book, float width) {
    const design d = book_describe(book);
    return book_foot_height(&d) + (d.binding == LEATHER ? medal_side(width) : width);
}

/** The picture at the foot of the spine. On leather it is a tooled medallion. */
static void spine_picture(target *t, const design *d, float foot) {
    const float w = t->w;
    if (d->binding != LEATHER) {
        const float top = t->h - foot - w;
        book_place_image(t, book_cover_picture(), (book_rect){0.0F, top, w, w}, PRINTED, top, top + 0.16F * w);
        return;
    }
    const float side = medal_side(w);
    const book_rect r = {(w - side) / 2.0F, t->h - foot - side, side, side};
    const float radius = book_medal_radius(d, side);
    book_fill_round(t, book_grown(r, 1.0F), radius > 0.0F ? radius + 1.0F : 0.0F, book_faded(d->foil, 0.72F * PRINTED));
    book_fill_round(t, r, radius, d->ground);
    plutovg_canvas_round_rect(t->canvas, r.x, r.y, r.w, r.h, radius, radius);
    book_fill_image(t, book_cover_picture(), r, PRINTED);
}

/** Light on the slightly curved spine. It lies above lettering and picture, so both look printed. */
static void spine_light(target *t, const design *d) {
    const float w = t->w;
    book_paint_grain(t, d->grain);
    const stop curve[] = {{0.0F, book_dark(77)},       {0.06F * w, book_dark(18)}, {0.13F * w, book_light(20)},
                          {0.34F * w, book_light(33)}, {0.58F * w, book_light(8)}, {0.74F * w, book_dark(0)},
                          {0.94F * w, book_dark(36)},  {w, book_dark(77)}};
    book_ramp(t, book_whole(t), 90.0F, curve, COUNT(curve));
    const stop ends[] = {{0.0F, book_dark(46)}, {6.0F, book_dark(0)}, {t->h - 6.0F, book_dark(0)}, {t->h, book_dark(46)}};
    book_ramp(t, book_whole(t), 180.0F, ends, COUNT(ends));
}

/** Hinge and light of the front, above its material. */
static void front_light(target *t, const design *d) {
    const float slope = book_linear_length(book_whole(t), 118.0F);
    book_paint_grain(t, d->grain);
    const stop sheen[] = {{0.0F, book_light(26)}, {0.4F * slope, book_light(0)}, {slope, book_dark(20)}};
    book_ramp(t, book_whole(t), 118.0F, sheen, COUNT(sheen));
    const stop edges[] = {{0.0F, book_light(56)}, {3.0F, book_light(0)}, {t->h - 4.0F, book_dark(0)}, {t->h, book_dark(64)}};
    book_ramp(t, book_whole(t), 180.0F, edges, COUNT(edges));
    const stop far[] = {{0.0F, book_dark(71)}, {2.0F, book_light(46)}, {5.0F, book_light(0)}};
    book_ramp(t, book_whole(t), 270.0F, far, COUNT(far));
    const stop hinge[] = {{0.0F, book_dark(77)},  {4.0F, book_light(43)}, {9.0F, book_light(13)},
                          {14.0F, book_dark(0)},  {17.0F, book_dark(20)}, {21.0F, book_dark(82)},
                          {24.0F, book_dark(26)}, {27.0F, book_light(56)}, {34.0F, book_light(0)}};
    book_ramp(t, book_whole(t), 90.0F, hinge, COUNT(hinge));
}

bool book_paint_spine(const book_info *book, float width, float height, float scale, uint8_t *pixels) {
    target t;
    if (!book_is_ready(book) || !book_target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const design d = prepare(book);
    const float foot = book_foot_height(&d);
    t.pale = d.pale;
    book_fill(&t, book_whole(&t), d.ground);
    book_paint_ground(&t, &d, false);
    spine_title(&t, &d);
    spine_picture(&t, &d, foot);
    spine_light(&t, &d);
    book_edge_strip(&t, book_asset_picture(BOOK_ASSET_WEAR_BOTTOM), book->wear * 1.7F, 360.0F, 20.0F, true, false);
    book_edge_strip(&t, book_asset_picture(BOOK_ASSET_WEAR_TOP), book->wear, 360.0F, 20.0F, false, false);
    break_edges(&t, book->wear);
    book_target_close(&t);
    return true;
}

bool book_paint_front(const book_info *book, float width, float height, float scale, float actions_height,
                      book_layout *layout, uint8_t *pixels) {
    target t;
    if (!book_is_ready(book) || !(actions_height >= 0.0F && actions_height <= height) ||
        !book_target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const design d = prepare(book);
    const arrangement a = book_arrange(&d, width, height, actions_height);
    t.pale = d.pale;
    book_fill(&t, book_whole(&t), d.ground);
    if (d.print == BOOK_PRINT_NONE || book->contents) {
        book_paint_ground(&t, &d, true);
    }
    if (d.print != BOOK_PRINT_NONE) {
        book_paint_print(&t, &d, &a);
    }
    book_paint_words_and_picture(&t, &d, &a);
    front_light(&t, &d);
    book_paint_sheet(&t, &d, &a);
    break_edges(&t, book->wear);
    if (layout != NULL) {
        layout->text = a.text;
        layout->text_height = a.text_full;
        layout->actions = (book_rect){a.area.x, a.actions_y, a.area.w, actions_height};
        layout->centered = book_is_centered(&d) ? 1.0F : 0.0F;
        layout->sheet = a.sheet;
        layout->close = book_close_area(&d, width, height);
    }
    book_target_close(&t);
    return true;
}

bool book_paint_text(const book_info *book, float width, float height, float scale, uint8_t *pixels) {
    target t;
    if (!book_is_ready(book) || !book_target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const design d = prepare(book);
    const lettering l = book_text_lettering();
    const int lines = book->contents ? (int)fmaxf(1.0F, roundf(height / TEXT_LINE)) : TEXT_LINES;
    (void)book_text_block(&t, &l, TEXT_LINE, d.text, book_whole(&t), book_is_centered(&d), lines);
    book_pour(&t, book_is_on_paper(&d) ? book_rgb(d.label_ink, 1.0F) : d.ink);
    book_target_close(&t);
    return true;
}

/** Moves a row of buttons that starts at 0 to its place in the room. */
static void place_row(const book_layout *layout, book_button *buttons, int count, float width) {
    const float rest = layout->actions.w - width;
    const float start = roundf(layout->actions.x + (layout->centered > 0.0F ? fmaxf(0.0F, rest / 2.0F) : 0.0F));
    for (int i = 0; i < count; i++) {
        buttons[i].box.x += start;
    }
}

/** Whether a button has no lettering in either state and shows a sign instead. */
static bool is_round(const char *const *labels, int button) {
    return labels[button * 2][0] == '\0' && labels[button * 2 + 1][0] == '\0';
}

/** Width of what has to share a row from this button on: all round buttons in a row of them, otherwise the button alone. */
static float width_together(const char *const *labels, const book_button *buttons, int count, int button) {
    float width = buttons[button].box.w;
    for (int i = button + 1; i < count && is_round(labels, i - 1) && is_round(labels, i); i++) {
        width += BUTTON_GAP + buttons[i].box.w;
    }
    return width;
}

book_row book_place_buttons(const book_layout *layout, const char *const *labels, int count, book_button *buttons) {
    const lettering l = {book_asset_font(BOOK_BUTTON_FONT), BOOK_BUTTON_TEXT, 0.0F};
    if (l.face == NULL) {
        return BOOK_ROW_FAILED;
    }
    // Whole points keep every host from rounding in its own way. Rounding down lifts the lettering to its optical middle.
    const float baseline = floorf((BOOK_BUTTON_HEIGHT + book_text_capital(&l)) / 2.0F);
    for (int i = 0; i < count; i++) {
        float w[2];
        for (int k = 0; k < 2; k++) {
            const char *name = labels[i * 2 + k];
            w[k] = book_text_width(&l, name, strlen(name));
        }
        const float width = fmaxf(BOOK_BUTTON_HEIGHT, ceilf(fmaxf(w[0], w[1])) + 2.0F * BUTTON_PADDING);
        buttons[i].box = (book_rect){0.0F, 0.0F, width, BOOK_BUTTON_HEIGHT};
        buttons[i].baseline = baseline;
        for (int k = 0; k < 2; k++) {
            buttons[i].text_x[k] = roundf(width - w[k]) / 2.0F;
        }
    }
    float x = 0.0F;
    float y = 0.0F;
    float widest = 0.0F;
    int first = 0;
    for (int i = 0; i < count; i++) {
        const bool follows_round = i > 0 && is_round(labels, i - 1) && is_round(labels, i);
        if (i > first && !follows_round && x + width_together(labels, buttons, count, i) > layout->actions.w) {
            place_row(layout, &buttons[first], i - first, x - BUTTON_GAP);
            first = i;
            x = 0.0F;
            y += BOOK_BUTTON_HEIGHT + BUTTON_GAP;
        }
        buttons[i].box.x = x;
        buttons[i].box.y = roundf(layout->actions.y) + y;
        widest = fmaxf(widest, x + buttons[i].box.w);
        x += buttons[i].box.w + BUTTON_GAP;
    }
    place_row(layout, &buttons[first], count - first, x - BUTTON_GAP);
    return widest <= layout->actions.w && y + BOOK_BUTTON_HEIGHT <= layout->actions.h ? BOOK_ROW_FITS : BOOK_ROW_TOO_LARGE;
}

void book_text_colors(const book_info *book, uint32_t *ground, uint32_t *ink) {
    const design d = book_describe(book);
    const bool on_paper = book_is_on_paper(&d);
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
