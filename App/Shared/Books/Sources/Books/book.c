/**
 * @file book.c
 * @brief The bindings. Everything about a book follows from its identifier, so it looks the same on every shelf.
 *
 * Leather with bands, diagonal stripes and the large initial are drawn so far.
 */
#include "book.h"
#include "draw.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

enum { LEATHER = 3, STRIPES = 8, INITIAL = 13 };

/** Loaded assets. The library is used from one thread at a time. */
static font *fonts[BOOK_ASSET_EDGE_TOP];
static plutovg_surface_t *textures[BOOK_ASSET_COUNT];
static plutovg_surface_t *cover;

/** Surface structure of the binding material. */
typedef enum { PLAIN, PLAIN_TOO, WOVEN, RIBBED, GRAINED } material;

/** Everything one book needs while it is painted. */
typedef struct {
    const book_info *info;
    int binding;
    const font *face;
    float size, spacing, title_top;
    material grain;
    color faint, soft, foil; /**< The lettering color in three strengths. */
} design;

bool book_load(book_asset asset, const uint8_t *data, size_t size) {
    if (data == NULL || size == 0U || size > (size_t)INT32_MAX || (int)asset < 0 || asset >= BOOK_ASSET_COUNT) {
        return false;
    }
    if (asset < BOOK_ASSET_EDGE_TOP) {
        font_close(fonts[asset]);
        fonts[asset] = font_open(data, size);
        return fonts[asset] != NULL;
    }
    plutovg_surface_destroy(textures[asset]);
    textures[asset] = plutovg_surface_load_from_image_data(data, (int)size);
    return textures[asset] != NULL;
}

bool book_set_cover(const uint8_t *data, size_t size) {
    plutovg_surface_destroy(cover);
    cover = data != NULL && size <= (size_t)INT32_MAX ? plutovg_surface_load_from_image_data(data, (int)size) : NULL;
    return cover != NULL;
}

bool book_use_cover(const uint8_t *pixels, int width, int height) {
    plutovg_surface_destroy(cover);
    cover = pixels != NULL && width > 0 && height > 0 && width <= 16384 && height <= 16384
                ? plutovg_surface_create(width, height)
                : NULL;
    for (int y = 0; cover != NULL && y < height; y++) {
        memcpy(&plutovg_surface_get_data(cover)[(size_t)y * (size_t)plutovg_surface_get_stride(cover)],
               &pixels[(size_t)y * (size_t)width * 4U], (size_t)width * 4U);
    }
    return cover != NULL;
}

/** Continues a hash over a string. */
static uint32_t hash_on(uint32_t h, const char *s) {
    for (; *s != '\0'; s++) {
        h = (h ^ (uint32_t)(uint8_t)*s) * 16777619U;
    }
    return h;
}

/** Fixed number for an identifier and the name of a property. */
static uint32_t number(const char *id, const char *name) {
    uint32_t h = hash_on(hash_on(2166136261U, "playable-3135-"), id);
    if (name != NULL) {
        h = hash_on(hash_on(h, "-"), name);
    }
    h ^= h >> 15U;
    h *= 2246822519U;
    return h ^ (h >> 13U);
}

/** One of n choices for a property. */
static int pick(const design *d, const char *name, int n) { return (int)(number(d->info->id, name) % (uint32_t)n); }

/** A value between two limits in fixed steps for a property. */
static float measure(const design *d, const char *name, float low, float high, float step) {
    return low + (float)pick(d, name, (int)lroundf((high - low) / step) + 1) * step;
}

int book_binding(const char *id) { return id != NULL ? (int)(number(id, NULL) % BOOK_BINDINGS) + 1 : 0; }

/** Number of the binding of a book: the assigned one, otherwise the one its identifier leads to. */
static int binding_of(const book_info *book) {
    return book->binding >= 1 && book->binding <= BOOK_BINDINGS ? book->binding : book_binding(book->id);
}

/** Collects what all bindings share. */
static design describe(const book_info *book) {
    design d;
    memset(&d, 0, sizeof d);
    d.info = book;
    d.binding = binding_of(book);
    d.face = fonts[d.binding == LEATHER ? BOOK_ASSET_SERIF : BOOK_ASSET_SANS];
    d.size = measure(&d, "groesse", 17.0F, 22.0F, 0.5F);
    d.spacing = measure(&d, "laufweite", -0.4F, 0.9F, 0.1F);
    d.title_top = measure(&d, "titel", 18.0F, 40.0F, 2.0F) + (d.binding == LEATHER ? 16.0F : 0.0F);
    d.grain = (material)pick(&d, "material", 5);
    d.faint = rgb(book->ink, 0.09F);
    d.soft = rgb(book->ink, 0.20F);
    d.foil = rgb(book->ink, 0.72F);
    return d;
}

/** True when everything needed for painting is there. */
static bool ready(const book_info *book) {
    bool ok = book != NULL && book->id != NULL && book->title != NULL && book->text != NULL;
    for (int i = 0; i < BOOK_ASSET_COUNT; i++) {
        ok = ok && (i < BOOK_ASSET_EDGE_TOP ? fonts[i] != NULL : textures[i] != NULL);
    }
    return ok;
}

/** The whole area of a target. */
static book_rect whole(const target *t) { return (book_rect){0.0F, 0.0F, t->w, t->h}; }

/** Paints a linear gradient from a plain list of stops. */
static void ramp(target *t, book_rect r, float degrees, const stop *s, int n) {
    gradient g = {.count = 0, .repeats = false};
    for (int i = 0; i < n; i++) {
        add_stop(&g, s[i].at, s[i].c);
    }
    fill_linear(t, r, degrees, &g);
}

#define COUNT(a) ((int)(sizeof(a) / sizeof((a)[0])))

/** Lays the structure of the material over a surface. */
static void grain(target *t, material m) {
    if (m == WOVEN || m == RIBBED) {
        gradient g = {.count = 0, .repeats = true};
        add_stop(&g, 0.0F, dark(m == WOVEN ? 11 : 10));
        add_stop(&g, 1.0F, dark(m == WOVEN ? 11 : 10));
        add_stop(&g, 1.0F, light(m == WOVEN ? 11 : 13));
        add_stop(&g, 2.0F, light(m == WOVEN ? 11 : 13));
        if (m == RIBBED) {
            add_stop(&g, 2.0F, dark(0));
            add_stop(&g, 3.0F, dark(0));
        } else {
            fill_linear(t, whole(t), 90.0F, &g);
        }
        fill_linear(t, whole(t), 0.0F, &g);
    } else if (m == GRAINED) {
        gradient hi = {.count = 0, .repeats = false};
        add_stop(&hi, 0.8F, light(31));
        add_stop(&hi, 1.4F, light(0));
        fill_dots(t, whole(t), 2.0F, 3.0F, 7.0F, 5.0F, &hi);
        gradient lo = {.count = 0, .repeats = false};
        add_stop(&lo, 0.8F, dark(31));
        add_stop(&lo, 1.4F, dark(0));
        fill_dots(t, whole(t), 0.0F, 0.0F, 5.0F, 7.0F, &lo);
    }
}

/** Removes what is broken out of the upper and lower edge. */
static void break_edges(target *t, float wear) {
    edge_strip(t, textures[BOOK_ASSET_EDGE_TOP], wear, 360.0F, 8.0F, false, true);
    edge_strip(t, textures[BOOK_ASSET_EDGE_BOTTOM], wear * 1.7F, 360.0F, 8.0F, true, true);
}

/** Diagonal stripes, the same on spine and front. */
static void stripes(target *t, const design *d) {
    static const float angles[] = {20.0F, 32.0F, 45.0F, 58.0F, 122.0F, 135.0F, 148.0F, 160.0F};
    const float wide = measure(d, "q2", 3.0F, 18.0F, 1.0F);
    const float gap = measure(d, "q3", 6.0F, 26.0F, 2.0F);
    const float line = measure(d, "q4", 0.0F, 3.0F, 1.0F);
    const color none = rgb(d->info->ink, 0.0F);
    gradient g = {.count = 0, .repeats = true};
    add_stop(&g, 0.0F, d->faint);
    add_stop(&g, wide, d->faint);
    add_stop(&g, wide + 0.5F, none);
    add_stop(&g, wide + gap * 0.5F, none);
    add_stop(&g, wide + gap * 0.5F + 0.3F, d->soft);
    add_stop(&g, wide + gap * 0.5F + line, d->soft);
    add_stop(&g, wide + gap * 0.5F + line + 0.3F, none);
    add_stop(&g, wide + gap + line, none);
    fill_linear(t, whole(t), angles[pick(d, "q1", COUNT(angles))], &g);
}

/** One raised band across a leather spine. */
static void band(target *t, float y) {
    const stop s[] = {{0.0F, dark(0)},   {1.0F, dark(77)},   {4.0F, light(89)},
                      {7.0F, light(26)}, {11.0F, dark(102)}, {13.0F, dark(0)}};
    ramp(t, (book_rect){0.0F, y, t->w, 13.0F}, 180.0F, s, COUNT(s));
}

/** First character of a title. */
static size_t first_char(const char *text) {
    size_t n = 1U;
    while (((uint8_t)text[n] & 0xC0U) == 0x80U) {
        n++;
    }
    return n;
}

/**
 * Adds the large initial to the current path, turned around the middle of its box.
 * The canvas stays turned, so an image can follow; the caller saves and restores it.
 */
static book_rect initial_path(target *t, const design *d, float size, float line, float center, float top) {
    char letter[8] = {0};
    size_t n = first_char(d->info->title);
    memcpy(letter, d->info->title, n < sizeof letter ? n : 1U);
    if (letter[0] >= 'a' && letter[0] <= 'z') {
        letter[0] = (char)(letter[0] - 'a' + 'A');
    }
    n = strlen(letter);
    const font *f = fonts[BOOK_ASSET_BLACK];
    const book_rect r = {center - text_width(f, size, 0.0F, letter, n) / 2.0F, top,
                         text_width(f, size, 0.0F, letter, n), line};
    plutovg_canvas_translate(t->canvas, r.x + r.w / 2.0F, r.y + r.h / 2.0F);
    plutovg_canvas_rotate(t->canvas, measure(d, "q4", -16.0F, 16.0F, 2.0F) * 3.14159265F / 180.0F);
    plutovg_canvas_translate(t->canvas, -r.x - r.w / 2.0F, -r.y - r.h / 2.0F);
    text_path(t, f, size, 0.0F, line, letter, n, r.x, r.y);
    return r;
}

/** How far the medaillon stands above the foot of a leather spine. */
#define LEATHER_FOOT 26.0F

/** Decoration of the spine below lettering and image. Returns how far the image stands above the foot. */
static float spine_binding(target *t, const design *d) {
    if (d->binding == LEATHER) {
        const float raised = measure(d, "q1", 42.0F, 88.0F, 2.0F);
        band(t, t->h - 79.0F - raised);
        band(t, t->h - 79.0F);
        band(t, t->h - 21.0F);
        band(t, 9.0F + (float)pick(d, "q2", 2) * 15.0F);
        band(t, 9.0F);
        return LEATHER_FOOT;
    }
    if (d->binding == STRIPES) {
        stripes(t, d);
    } else if (d->binding == INITIAL) {
        const float size = measure(d, "q1", 180.0F, 340.0F, 10.0F);
        const float line = size * 0.72F;
        plutovg_canvas_save(t->canvas);
        (void)initial_path(t, d, size, line, t->w / 2.0F, t->h - measure(d, "q2", 30.0F, 120.0F, 6.0F) - line);
        const color c = rgb(d->info->ink, measure(d, "q3", 0.10F, 0.22F, 0.02F));
        plutovg_canvas_set_rgba(t->canvas, c.r, c.g, c.b, c.a);
        plutovg_canvas_fill(t->canvas);
        plutovg_canvas_restore(t->canvas);
    }
    return 0.0F;
}

/** Radius of the leather medaillon for a side length. */
static float medal_radius(const design *d, float side) {
    static const float radii[] = {-1.0F, -1.0F, 9.0F, 0.0F};
    const float r = radii[pick(d, "q5", COUNT(radii))];
    return r < 0.0F ? side / 2.0F : r;
}

/** Fills a rounded rectangle that is larger than a given one on all sides. */
static void rounded(target *t, book_rect r, float radius, float grow, color c) {
    const float k = radius > 0.0F ? radius + grow : 0.0F;
    plutovg_canvas_set_rgba(t->canvas, c.r, c.g, c.b, c.a);
    plutovg_canvas_round_rect(t->canvas, r.x - grow, r.y - grow, r.w + 2.0F * grow, r.h + 2.0F * grow, k, k);
    plutovg_canvas_fill(t->canvas);
}

/** Size of the note behind the title, its distance from the title and the least room it needs. */
#define NOTE_SIZE 14.5F
#define NOTE_GAP 16.0F
#define NOTE_ROOM 48.0F
/** Size of the title of a live book. */
#define LIVE_SIZE 27.0F

/** One run of lettering, shortened with an ellipsis when it is longer than its room. */
typedef struct {
    const font *face;
    const char *text;
    float size, spacing;
    size_t length;        /**< Bytes that fit. */
    float tail;           /**< Width of the ellipsis, or 0. */
    float width;          /**< Width including the ellipsis. */
} lettering;

static const char dots[] = "\xE2\x80\xA6";

/** Fits a text into its room. */
static lettering letter(const font *face, float size, float spacing, const char *text, float room) {
    lettering l = {face, text, size, spacing, strlen(text), 0.0F, 0.0F};
    l.width = text_width(face, size, spacing, text, l.length);
    if (l.width > room) {
        l.tail = text_width(face, size, spacing, dots, 3U);
        l.length = text_fit(face, size, spacing, text, room - l.tail);
        l.width = text_width(face, size, spacing, text, l.length) + l.tail;
    }
    return l;
}

/** Prints a run from x on, in the middle of the turned spine. */
static void print_letters(target *t, const lettering *l, float x, color c) {
    text_path(t, l->face, l->size, l->spacing, l->size, l->text, l->length, x, -l->size / 2.0F);
    if (l->tail > 0.0F) {
        text_path(t, l->face, l->size, l->spacing, l->size, dots, 3U, x + l->width - l->tail, -l->size / 2.0F);
    }
    plutovg_canvas_set_rgba(t->canvas, c.r, c.g, c.b, c.a);
    plutovg_canvas_fill(t->canvas);
}

/** Title and note along the spine. */
static void spine_title(target *t, const design *d, float room) {
    const book_info *info = d->info;
    const float size = fminf(info->live ? LIVE_SIZE : d->size, 0.66F * t->w);
    const bool up = !info->english && number(info->id, "richtung") % 5U < 2U;
    const lettering title = letter(d->face, size, d->spacing, info->title, room);
    const float rest = room - title.width - NOTE_GAP;
    const bool noted = info->note != NULL && info->note[0] != '\0' && rest >= NOTE_ROOM;
    const lettering note = letter(d->binding == LEATHER ? d->face : fonts[BOOK_ASSET_TEXT], fminf(NOTE_SIZE, size), 0.0F,
                                  noted ? info->note : "", fmaxf(rest, 0.0F));
    const float w = title.width + (noted ? NOTE_GAP + note.width : 0.0F);
    plutovg_canvas_save(t->canvas);
    plutovg_canvas_translate(t->canvas, t->w / 2.0F, d->title_top + w / 2.0F);
    plutovg_canvas_rotate(t->canvas, up ? -1.57079633F : 1.57079633F);
    print_letters(t, &title, -w / 2.0F, rgb(info->ink, 1.0F));
    if (noted) {
        print_letters(t, &note, w / 2.0F - note.width, rgb(info->ink, 0.82F));
    }
    plutovg_canvas_restore(t->canvas);
}

/** Light on the slightly curved spine. It lies above lettering and image, so both look printed. */
static void spine_light(target *t, const design *d) {
    const float w = t->w;
    grain(t, d->grain);
    const stop curve[] = {{0.0F, dark(77)},        {0.06F * w, dark(18)}, {0.13F * w, light(20)}, {0.34F * w, light(33)},
                          {0.58F * w, light(8)},   {0.74F * w, dark(0)},  {0.94F * w, dark(36)},  {w, dark(77)}};
    ramp(t, whole(t), 90.0F, curve, COUNT(curve));
    const stop ends[] = {{0.0F, dark(46)}, {6.0F, dark(0)}, {t->h - 6.0F, dark(0)}, {t->h, dark(46)}};
    ramp(t, whole(t), 180.0F, ends, COUNT(ends));
}

/** Side length of the medaillon on a leather spine. */
static float medal_side(float width) { return fminf(34.0F, 0.72F * width); }

float book_spine_foot(const book_info *book, float width) {
    return binding_of(book) == LEATHER ? LEATHER_FOOT + medal_side(width) : width;
}

bool book_paint_spine(const book_info *book, float width, float height, float scale, uint8_t *pixels) {
    target t;
    if (!ready(book) || !target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const design d = describe(book);
    fill(&t, whole(&t), rgb(book->color, 1.0F));
    const float foot = spine_binding(&t, &d);
    spine_title(&t, &d, height - width - 16.0F - d.title_top - foot - (book->live ? BOOK_LIVE_ROOM : 0.0F));
    if (d.binding == LEATHER) {
        const float side = medal_side(width);
        const book_rect r = {(width - side) / 2.0F, height - foot - side, side, side};
        const float radius = medal_radius(&d, side);
        rounded(&t, r, radius, 1.0F, rgb(book->ink, 0.72F * 0.94F));
        rounded(&t, r, radius, 0.0F, rgb(book->color, 1.0F));
        plutovg_canvas_round_rect(t.canvas, r.x, r.y, r.w, r.h, radius, radius);
        fill_image(&t, cover, r, 0.94F);
    } else {
        place_image(&t, cover, (book_rect){0.0F, height - foot - width, width, width}, 0.94F, 0.16F * width);
    }
    spine_light(&t, &d);
    edge_strip(&t, textures[BOOK_ASSET_WEAR_BOTTOM], book->wear * 1.7F, 360.0F, 20.0F, true, false);
    edge_strip(&t, textures[BOOK_ASSET_WEAR_TOP], book->wear, 360.0F, 20.0F, false, false);
    break_edges(&t, book->wear);
    target_close(&t);
    return true;
}

/** Hinge and light of the front, above everything printed on it. */
static void front_light(target *t, const design *d) {
    const float slope = linear_length(whole(t), 118.0F);
    grain(t, d->grain);
    const stop sheen[] = {{0.0F, light(26)}, {0.4F * slope, light(0)}, {slope, dark(20)}};
    ramp(t, whole(t), 118.0F, sheen, COUNT(sheen));
    const stop edges[] = {{0.0F, light(56)}, {3.0F, light(0)}, {t->h - 4.0F, dark(0)}, {t->h, dark(64)}};
    ramp(t, whole(t), 180.0F, edges, COUNT(edges));
    const stop far[] = {{0.0F, dark(71)}, {2.0F, light(46)}, {5.0F, light(0)}};
    ramp(t, whole(t), 270.0F, far, COUNT(far));
    const stop hinge[] = {{0.0F, dark(77)},  {4.0F, light(43)},  {9.0F, light(13)},  {14.0F, dark(0)}, {17.0F, dark(20)},
                          {21.0F, dark(82)}, {24.0F, dark(26)}, {27.0F, light(56)}, {34.0F, light(0)}};
    ramp(t, whole(t), 90.0F, hinge, COUNT(hinge));
}

/** Words of the front and the room they have. */
typedef struct {
    book_rect area;       /**< Room inside the margins. */
    bool centered;
    float size;           /**< Title size. */
    float text_height;    /**< Visible height of the description. */
    float text_full;      /**< Height of the whole description. */
    float image;          /**< Side length of the image, 0 without one. */
    float image_height;   /**< Height it takes in the column. */
    float title_y, image_y, text_y, actions_y;
} arrangement;

/** Height of the title at its current size. */
static float title_height(const design *d, const arrangement *a) {
    return 1.06F * a->size *
           (float)text_block(NULL, d->face, a->size, d->spacing, 0.0F, d->info->title, a->area, false, 9);
}

/** Description size and line height in points. */
#define TEXT_SIZE 15.5F
#define TEXT_LINE 22.01F
/** Most lines of a description; far more than any podcast needs. */
#define TEXT_LINES 150
/** Lines shown at once; a half line more hints at the rest. */
#define TEXT_SHOWN 4

/** Sizes title and image until every word stays whole and everything fits onto the front. */
static arrangement arrange(const target *t, const design *d, float actions) {
    const float w = t->w;
    const float h = t->h;
    const size_t length = strlen(d->info->title);
    const float shorter = length > 24U ? 0.68F : length > 14U ? 0.84F : 1.0F;
    const bool leather = d->binding == LEATHER;
    arrangement a;
    memset(&a, 0, sizeof a);
    a.centered = leather;
    a.area = leather ? (book_rect){72.0F, 60.0F, w - 118.0F, h - 102.0F} : (book_rect){56.0F, 40.0F, w - 86.0F, h - 70.0F};
    a.size = shorter * (leather ? fmaxf(20.0F, fminf(0.09F * w, 40.0F)) : fmaxf(26.0F, fminf(0.094F * w, 40.0F)));
    for (int i = 0; i < 30 && a.size > 13.0F && widest_word(d->face, a.size, d->spacing, d->info->title) > a.area.w - 3.0F;
         i++) {
        a.size *= 0.95F;
    }
    a.image = leather ? fminf(0.52F * w, 0.38F * h) : d->binding == STRIPES ? fminf(0.60F * w, 0.46F * h) : 0.0F;
    const int lines = text_block(NULL, fonts[BOOK_ASSET_TEXT], TEXT_SIZE, 0.0F, 0.0F, d->info->text, a.area, false, TEXT_LINES);
    a.text_full = TEXT_LINE * (float)lines;
    a.text_height = lines > TEXT_SHOWN ? TEXT_LINE * ((float)TEXT_SHOWN + 0.5F) : a.text_full;
    float free_room = 0.0F;
    for (int i = 0; i < 17; i++) {
        // The photo has a white border: 8 on three sides and 26 below, plus margins of 8 and 14
        a.image_height = a.image > 0.0F ? (leather ? a.image : a.image + 18.0F + 22.0F) : 0.0F;
        const float gaps = a.image > 0.0F ? 48.0F : 32.0F;
        free_room = a.area.h - title_height(d, &a) - a.image_height - a.text_height - actions - gaps;
        if (free_room >= 0.0F) {
            break;
        }
        if (a.image > 0.0F && i % 3 < 2) {
            a.image *= 0.93F;
        } else if (a.size > 15.0F) {
            a.size *= 0.95F;
        }
    }
    free_room = fmaxf(free_room, 0.0F);
    if (leather) {
        const float gap = 16.0F + free_room / 3.0F;
        a.title_y = a.area.y;
        a.image_y = a.title_y + title_height(d, &a) + gap;
        a.text_y = a.image_y + a.image_height + gap;
        a.actions_y = a.text_y + a.text_height + gap;
    } else {
        a.image_y = a.area.y;
        a.title_y = a.area.y + (a.image > 0.0F ? a.image_height + 16.0F : free_room);
        a.text_y = a.title_y + title_height(d, &a) + 16.0F;
        a.actions_y = a.text_y + a.text_height + 16.0F;
    }
    return a;
}

/** Front of the leather binding: tooled frame and the cover as a medaillon. */
static void leather_front(target *t, const design *d, const arrangement *a) {
    static const line_style styles[] = {LINE_DOUBLE, LINE_SOLID, LINE_RIDGE, LINE_DOTTED};
    const float pore = measure(d, "q3", 4.0F, 9.0F, 1.0F);
    gradient hi = {.count = 0, .repeats = false};
    add_stop(&hi, 1.0F, light(23));
    add_stop(&hi, 1.6F, light(0));
    fill_dots(t, whole(t), 2.0F, 3.0F, 7.0F, pore, &hi);
    gradient lo = {.count = 0, .repeats = false};
    add_stop(&lo, 1.0F, dark(23));
    add_stop(&lo, 1.6F, dark(0));
    fill_dots(t, whole(t), 0.0F, 0.0F, pore, 6.0F, &lo);
    frame(t, (book_rect){40.0F, 13.0F, t->w - 53.0F, t->h - 26.0F}, 4.0F, styles[pick(d, "q4", COUNT(styles))],
          rgb(d->info->ink, 0.72F * 0.7F));
    const book_rect r = {a->area.x + (a->area.w - a->image) / 2.0F, a->image_y, a->image, a->image};
    const float radius = medal_radius(d, a->image);
    const color ground = rgb(d->info->color, 1.0F);
    rounded(t, r, radius, 12.0F, d->foil);
    rounded(t, r, radius, 11.0F, ground);
    rounded(t, r, radius, 7.0F, d->foil);
    rounded(t, r, radius, 5.0F, ground);
    plutovg_canvas_round_rect(t->canvas, r.x, r.y, r.w, r.h, radius, radius);
    fill_image(t, cover, r, 1.0F);
}

/** Front with diagonal stripes: the cover as a photo, glued on slightly askew. */
static void stripes_front(target *t, const design *d, const arrangement *a) {
    const book_rect photo = {a->area.x + 4.0F, a->image_y + 8.0F, a->image, a->image + 18.0F};
    const float cx = photo.x + photo.w / 2.0F;
    const float cy = photo.y + photo.h / 2.0F;
    stripes(t, d);
    fill_shadow(t, (book_rect){photo.x + 0.2F, photo.y + 3.0F, photo.w, photo.h}, -4.0F, 9.0F, dark(102));
    plutovg_canvas_save(t->canvas);
    plutovg_canvas_translate(t->canvas, cx, cy);
    plutovg_canvas_rotate(t->canvas, -4.0F * 3.14159265F / 180.0F);
    plutovg_canvas_translate(t->canvas, -cx, -cy);
    rounded(t, photo, 2.0F, 0.0F, light(255));
    const book_rect in = {photo.x + 8.0F, photo.y + 8.0F, photo.w - 16.0F, photo.w - 16.0F};
    plutovg_canvas_rect(t->canvas, in.x, in.y, in.w, in.h);
    fill_image(t, cover, in, 1.0F);
    plutovg_canvas_restore(t->canvas);
}

/** Front with the large initial, which shows the cover. */
static void initial_front(target *t, const design *d, const arrangement *a) {
    const float turn = fabsf(measure(d, "q4", -16.0F, 16.0F, 2.0F)) * 3.14159265F / 180.0F;
    const size_t n = first_char(d->info->title);
    float size = fminf(1.18F * t->w, 0.86F * t->h);
    float width = 0.0F;
    // The letter gives way to the title instead of lying under it
    for (int i = 0; i < 40; i++) {
        width = text_width(fonts[BOOK_ASSET_BLACK], size, 0.0F, d->info->title, n);
        const float line = 0.8F * size;
        if (line <= 80.0F || 28.0F + line / 2.0F + (line * cosf(turn) + width * sinf(turn)) / 2.0F <= a->title_y - 10.0F) {
            break;
        }
        size *= 0.95F;
    }
    plutovg_canvas_save(t->canvas);
    const book_rect r = initial_path(t, d, size, 0.8F * size, 42.0F + width / 2.0F, 28.0F);
    plutovg_path_t *path = plutovg_path_clone(plutovg_canvas_get_path(t->canvas));
    fill_image(t, cover, r, 1.0F);
    if (path != NULL) {
        plutovg_canvas_set_rgba(t->canvas, d->foil.r, d->foil.g, d->foil.b, d->foil.a);
        plutovg_canvas_set_line_width(t->canvas, 2.0F);
        plutovg_canvas_stroke_path(t->canvas, path);
        plutovg_path_destroy(path);
    }
    plutovg_canvas_restore(t->canvas);
}

bool book_paint_front(const book_info *book, float width, float height, float scale, float actions_height,
                      book_layout *layout, uint8_t *pixels) {
    target t;
    if (!ready(book) || !target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const design d = describe(book);
    const arrangement a = arrange(&t, &d, actions_height);
    fill(&t, whole(&t), rgb(book->color, 1.0F));
    if (d.binding == LEATHER) {
        leather_front(&t, &d, &a);
    } else if (d.binding == STRIPES) {
        stripes_front(&t, &d, &a);
    } else if (d.binding == INITIAL) {
        initial_front(&t, &d, &a);
    }
    const color ink = rgb(book->ink, 1.0F);
    plutovg_canvas_set_rgba(t.canvas, ink.r, ink.g, ink.b, ink.a);
    (void)text_block(&t, d.face, a.size, d.spacing, 1.06F * a.size, book->title,
                     (book_rect){a.area.x, a.title_y, a.area.w, 0.0F}, a.centered, 9);
    plutovg_canvas_fill(t.canvas);
    front_light(&t, &d);
    break_edges(&t, book->wear);
    if (layout != NULL) {
        layout->text = (book_rect){a.area.x, a.text_y, a.area.w, a.text_height};
        layout->text_height = a.text_full;
        layout->actions = (book_rect){a.area.x, a.actions_y, a.area.w, actions_height};
        layout->centered = a.centered ? 1.0F : 0.0F;
        layout->close = (book_rect){width - 48.0F, 10.0F, 40.0F, 40.0F};
    }
    target_close(&t);
    return true;
}

bool book_paint_text(const book_info *book, float width, float height, float scale, uint8_t *pixels) {
    target t;
    if (!ready(book) || !target_open(&t, width, height, scale, pixels)) {
        return false;
    }
    const color ink = rgb(book->ink, 1.0F);
    plutovg_canvas_set_rgba(t.canvas, ink.r, ink.g, ink.b, ink.a);
    (void)text_block(&t, fonts[BOOK_ASSET_TEXT], TEXT_SIZE, 0.0F, TEXT_LINE, book->text, whole(&t),
                     binding_of(book) == LEATHER, TEXT_LINES);
    plutovg_canvas_fill(t.canvas);
    target_close(&t);
    return true;
}

/** Room between the lettering of a button and its ends, and between two buttons. */
#define BUTTON_PADDING 18.0F
#define BUTTON_GAP 8.0F

bool book_place_buttons(const book_layout *layout, const char *const *labels, int count, book_button *buttons) {
    const font *f = fonts[BOOK_ASSET_SANS];
    if (f == NULL) {
        return false;
    }
    // Whole points keep every host from rounding in its own way. Rounding down lifts the lettering to its optical middle.
    const float baseline = floorf((BOOK_BUTTON_HEIGHT + text_capital(f, BOOK_BUTTON_TEXT)) / 2.0F);
    float x = 0.0F;
    for (int i = 0; i < count; i++) {
        float w[2];
        for (int k = 0; k < 2; k++) {
            const char *label = labels[i * 2 + k];
            w[k] = text_width(f, BOOK_BUTTON_TEXT, 0.0F, label, strlen(label));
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

uint32_t book_button_color(const book_info *book, bool filled, book_button_state state) {
    static const float shares[2][3] = {{0.13F, 0.22F, 0.32F}, {1.0F, 0.90F, 0.78F}};
    const float k = shares[filled ? 1 : 0][state];
    uint32_t mixed = 0U;
    for (uint32_t shift = 0U; shift < 24U; shift += 8U) {
        const float ink = (float)((book->ink >> shift) & 255U);
        const float ground = (float)((book->color >> shift) & 255U);
        mixed |= (uint32_t)(ground + (ink - ground) * k + 0.5F) << shift;
    }
    return mixed;
}
