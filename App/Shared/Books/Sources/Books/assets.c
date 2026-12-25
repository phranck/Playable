/**
 * @file assets.c
 * @brief Loads fonts, textures and covers. The library is used from one thread at a time.
 */
#include "assets.h"
#include <string.h>

/** Number of fonts; all assets behind them are textures. */
#define FONTS BOOK_ASSET_EDGE_TOP
/** Largest accepted side of a cover in pixels. */
#define MAX_SIDE 16384

static font *fonts[FONTS];
static picture *textures[BOOK_ASSET_COUNT];
static picture *cover;

/** The font that helps out for characters missing in another one. */
static book_asset stand_in(book_asset asset) {
    switch (asset) {
    case BOOK_ASSET_GELASIO:
    case BOOK_ASSET_BASKERVVILLE:
    case BOOK_ASSET_VOLLKORN:
    case BOOK_ASSET_GARAMOND:
    case BOOK_ASSET_LORA:
    case BOOK_ASSET_PLAYFAIR:
    case BOOK_ASSET_ITALIC:
    case BOOK_ASSET_INITIAL_SERIF:
        return BOOK_ASSET_SOURCE_SERIF;
    case BOOK_ASSET_SOURCE_SERIF:
    case BOOK_ASSET_INTER:
    case BOOK_ASSET_TEXT_MORE:
        return BOOK_ASSET_HAN;
    case BOOK_ASSET_TEXT:
        return BOOK_ASSET_TEXT_MORE;
    case BOOK_ASSET_HAN:
        return BOOK_ASSET_HANGUL;
    case BOOK_ASSET_HANGUL:
        return BOOK_ASSET_COUNT;
    default:
        return BOOK_ASSET_INTER;
    }
}

/** Connects every font with the one that helps out. */
static void link_fonts(void) {
    for (int i = 0; i < (int)FONTS; i++) {
        const book_asset next = stand_in((book_asset)i);
        if (fonts[i] != NULL) {
            book_font_link(fonts[i], next < FONTS ? fonts[next] : NULL);
        }
    }
}

/** Decodes an image file. */
static picture *decode(const uint8_t *data, size_t size) {
    return data != NULL && size > 0U && size <= (size_t)INT32_MAX
               ? book_picture_open(plutovg_surface_load_from_image_data(data, (int)size))
               : NULL;
}

bool book_load(book_asset asset, const uint8_t *data, size_t size) {
    if (data == NULL || size == 0U || (int)asset < 0 || asset >= BOOK_ASSET_COUNT) {
        return false;
    }
    if (asset < FONTS) {
        book_font_close(fonts[asset]);
        fonts[asset] = book_font_open(data, size);
        link_fonts();
        return fonts[asset] != NULL;
    }
    book_picture_close(textures[asset]);
    textures[asset] = decode(data, size);
    return textures[asset] != NULL;
}

bool book_set_cover(const uint8_t *data, size_t size) {
    book_picture_close(cover);
    cover = decode(data, size);
    return cover != NULL;
}

bool book_use_cover(const uint8_t *pixels, int width, int height) {
    book_picture_close(cover);
    cover = NULL;
    if (pixels == NULL || width < 1 || height < 1 || width > MAX_SIDE || height > MAX_SIDE) {
        return false;
    }
    plutovg_surface_t *copy = plutovg_surface_create(width, height);
    const size_t row = (size_t)width * 4U;
    for (size_t y = 0U; copy != NULL && y < (size_t)height; y++) {
        memcpy(&plutovg_surface_get_data(copy)[y * (size_t)plutovg_surface_get_stride(copy)], &pixels[y * row], row);
    }
    cover = book_picture_open(copy);
    return cover != NULL;
}

const font *book_asset_font(book_asset asset) { return fonts[asset]; }

const picture *book_asset_picture(book_asset asset) { return textures[asset]; }

const picture *book_cover_picture(void) { return cover; }

bool book_is_ready(const book_info *book) {
    bool ok = book != NULL && book->id != NULL && book->title != NULL && book->text != NULL;
    for (int i = 0; i < (int)BOOK_ASSET_COUNT; i++) {
        ok = ok && (i < (int)FONTS ? fonts[i] != NULL : textures[i] != NULL);
    }
    return ok;
}
