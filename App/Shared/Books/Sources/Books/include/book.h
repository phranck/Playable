/**
 * @file book.h
 * @brief Draws and moves the podcast books of the shelf, identically in the app and in the browser.
 *
 * The library computes finished pixels. A host only decodes covers, shows the images and plays the motion.
 *
 * Sizes are points, measured from the top left corner. All functions that paint accept a width and a height from 1 to 4096
 * points and a scale from 0.5 to 4 pixels per point. They refuse everything else, NaN included, and leave the pixels alone.
 *
 * A picture is lroundf(width * scale) pixels wide and lroundf(height * scale) pixels high: rounded to the nearest whole
 * number, halves upwards. A host has to provide exactly these width * height * 4 bytes. Both products are computed as float.
 */
#ifndef BOOK_H
#define BOOK_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/** Number of motion frames returned by book_motion(). */
#define BOOK_FRAMES 49
/** Duration of the pull-out motion in milliseconds. */
#define BOOK_DURATION_MS 820
/** Viewing distance of the perspective in points. */
#define BOOK_PERSPECTIVE 1900.0F
/** Vertical growth of a spine under the pointer; its width never changes. */
#define BOOK_HOVER_SCALE 1.028F
/** Duration of that growth in milliseconds. */
#define BOOK_HOVER_MS 160
/** Height in points over which scrolling text runs out at both ends. */
#define BOOK_FADE 14.0F
/** Height of a button in points; its ends are half circles. */
#define BOOK_BUTTON_HEIGHT 38.0F
/** Size of the lettering on buttons, set in BOOK_BUTTON_FONT. */
#define BOOK_BUTTON_TEXT 13.0F
/** Edge length of the drawn close cross, whose lines end in half circles. */
#define BOOK_CROSS 10.0F
/** Thickness of its lines. */
#define BOOK_CROSS_LINE 2.0F
/** Number of bindings; fixed forever, because it decides which book gets which. */
#define BOOK_BINDINGS 42
/** Width of the narrowest book in points; fixed forever like the bindings. */
#define BOOK_NARROWEST 46
/** Width of the widest book in points; fixed forever like the bindings. */
#define BOOK_WIDEST 58

/** Length of a permanent ID with its closing zero. */
#define BOOK_ID_BYTES 37

/** Bundled fonts and textures a host has to load once. All fonts are TrueType, all textures PNG. */
typedef enum {
    BOOK_ASSET_SOURCE_SERIF, /**< Title font; also holds Greek and Cyrillic for all serif titles. */
    BOOK_ASSET_GELASIO,
    BOOK_ASSET_BASKERVVILLE,
    BOOK_ASSET_VOLLKORN,
    BOOK_ASSET_GARAMOND,
    BOOK_ASSET_LORA,
    BOOK_ASSET_PLAYFAIR,
    BOOK_ASSET_INTER,        /**< Title font; also holds Greek and Cyrillic for all other titles. */
    BOOK_ASSET_FIGTREE,
    BOOK_ASSET_JOST,
    BOOK_ASSET_CABIN,
    BOOK_ASSET_YSABEAU,
    BOOK_ASSET_ARIMO,
    BOOK_ASSET_NUNITO,
    BOOK_ASSET_ROUNDED,
    BOOK_ASSET_JETBRAINS_MONO,
    BOOK_ASSET_BITTER,
    BOOK_ASSET_COURIER_PRIME,
    BOOK_ASSET_ITALIC,       /**< Title font of some marbled books. */
    BOOK_ASSET_INITIAL_SERIF,/**< Heavy capitals for the large initial. */
    BOOK_ASSET_INITIAL_SANS, /**< The same without serifs. */
    BOOK_ASSET_TEXT,         /**< Font of the description. */
    BOOK_ASSET_TEXT_MORE,    /**< Greek and Cyrillic for the description. */
    BOOK_ASSET_HAN,          /**< Chinese and Japanese for everything. */
    BOOK_ASSET_HANGUL,       /**< Korean for everything. */
    BOOK_ASSET_EDGE_TOP,     /**< Alpha mask of the worn top edge. */
    BOOK_ASSET_EDGE_BOTTOM,  /**< Alpha mask of the worn bottom edge. */
    BOOK_ASSET_WEAR_TOP,     /**< Rubbed color at the top of the spine. */
    BOOK_ASSET_WEAR_BOTTOM,  /**< Rubbed color at the bottom of the spine. */
    BOOK_ASSET_MARBLE,       /**< Marbled paper. */
    BOOK_ASSET_COUNT         /**< Number of assets. */
} book_asset;

/** Font of the lettering on buttons. */
#define BOOK_BUTTON_FONT BOOK_ASSET_FIGTREE

/** What the podcast itself contributes to its book. Strings are UTF-8 and stay owned by the caller. */
typedef struct {
    const char *id;       /**< Permanent identifier; the look of the book follows from it. */
    const char *title;    /**< Title of the podcast. */
    const char *text;     /**< Description printed on the front. */
    const char *creator;  /**< Who makes the podcast, on a line of its own above the description, or NULL. */
    uint32_t color;       /**< Color of the book as 0xRRGGBB. */
    uint32_t ink;         /**< Color of the lettering as 0xRRGGBB. */
    int binding;          /**< Assigned number of the binding, or 0 when the identifier decides. */
    float wear;           /**< Horizontal offset of the worn edges in points. NaN and infinity count as 0. */
    bool english;         /**< English spines always read from top to bottom. */
    const char *note;     /**< Small addition behind the title on the spine, or NULL. */
    bool short_note;      /**< The note may end in an ellipsis, such as the title of an episode. Else it is left out where it has no room. */
    bool live;            /**< On air: larger lettering. */
    bool strong_note;     /**< The note is as strong as the title, for readers who need more contrast. */
    float controls;       /**< Height above the image of the spine that stays free for the controls of the host. */
    float reserve;        /**< Height above the controls that the title leaves free as well, whilst the note may stand there. */
    bool contents;        /**< The front has a compact head, and below it a glued-on sheet for the contents of the host. */
    uint32_t paper;       /**< Color of that sheet as 0xRRGGBB. */
} book_info;

/** How a front shows the cover. */
typedef enum {
    BOOK_PRINT_NONE,      /**< Framed or in the part of the front its binding has for it. */
    BOOK_PRINT_FADING,    /**< Over the whole front in all its colors, running into the color of the book behind the words. */
    BOOK_PRINT_TONED,     /**< Over the whole front in tones of the book's color. */
    BOOK_PRINT_BANDED     /**< Over the whole front in all its colors, with a band of cloth or paper for the words. */
} book_print;

/** A rectangle in points. */
typedef struct {
    float x, y, w, h;
} book_rect;

/** Places on the front that a host fills with something the user can operate. */
typedef struct {
    book_rect text;       /**< Window onto the description, in points. */
    float text_height;    /**< Full height of the description. It scrolls when this exceeds the window; above a sheet it is cut there. */
    book_rect actions;    /**< Room for the buttons. */
    float centered;       /**< 1 when buttons stand in the middle, otherwise 0. */
    book_rect close;      /**< Area of the close button; the cross stands in its middle. */
    book_rect sheet;      /**< The glued-on sheet, empty on a front without one. */
} book_layout;

/** Place of one button and of the lettering on it. A host adds no measure of its own. */
typedef struct {
    book_rect box;        /**< The button on the front, in points. */
    float text_x[2];      /**< Where the lettering starts, from the left of the button, for either label. */
    float baseline;       /**< Baseline of the lettering, from the top of the button. */
} book_button;

/** Whether book_place_buttons() could place a row. */
typedef enum {
    BOOK_ROW_FAILED,      /**< Nothing was placed, because the font is missing. */
    BOOK_ROW_FITS,        /**< All buttons lie within their room. */
    BOOK_ROW_TOO_LARGE    /**< The buttons were placed and need more than their room. */
} book_row;

/** What the pointer does to a button. */
typedef enum { BOOK_BUTTON_IDLE, BOOK_BUTTON_OVER, BOOK_BUTTON_DOWN } book_button_state;

/** One frame of the pull-out motion. */
typedef struct {
    float x, y, z;        /**< Translation of the book in points. */
    float scale_y;        /**< Vertical growth left over from hovering. */
    float angle;          /**< Rotation around the hinge in degrees. */
    float shade_front;    /**< Darkness of the front, 0 to 1. */
    float shade_spine;    /**< Darkness of the spine, 0 to 1. */
    float cast_opacity;   /**< Opacity of the shadow behind the book. */
    float cast_x;         /**< Translation of that shadow in points. */
    float cast_scale;     /**< Horizontal scale of that shadow. */
} book_frame;

/**
 * Loads one bundled asset. The bytes are copied.
 * @return false when the asset cannot be read
 */
bool book_load(book_asset asset, const uint8_t *data, size_t size);

/**
 * Decodes the cover used by the following calls.
 * @return false when the data is no readable image
 */
bool book_set_cover(const uint8_t *data, size_t size);

/**
 * Uses pixels a host has already decoded as the cover of the following calls. The pixels are copied.
 * @param pixels premultiplied BGRA without padding, or NULL for a podcast without a cover
 * @param width  width in pixels
 * @param height height in pixels
 * @return false when there is no cover afterwards
 */
bool book_use_cover(const uint8_t *pixels, int width, int height);

/**
 * Permanent ID of a podcast that names none itself: the UUIDv5 the Podcasting 2.0 namespace derives from its feed address.
 * Scheme and closing slashes do not count.
 * @param address address of the feed
 * @param id      receives 36 characters and a closing zero
 * @return false when the address is missing or has no content
 */
bool book_permanent_id(const char *address, char id[BOOK_ID_BYTES]);

/** Number of the binding, 1 to BOOK_BINDINGS, that belongs to an identifier. */
int book_binding(const char *id);

/**
 * Width of the spine that belongs to an identifier. A host gives the book this width wherever and in whatever state it shows it.
 * @param id permanent identifier, or NULL
 * @return whole points from BOOK_NARROWEST to BOOK_WIDEST, and BOOK_NARROWEST for NULL
 */
int book_width(const char *id);

/**
 * True for the books that are light whatever color their cover has. It follows from the identifier alone and never changes.
 * Who chooses the colors of a book uses it, the renderer itself does not.
 */
bool book_prefers_light(const char *id);

/**
 * How the front of a book shows its cover. It follows from identifier and binding alone and never changes. A book that has no
 * cover is painted as with ::BOOK_PRINT_NONE.
 */
book_print book_print_of(const book_info *book);

/** True when a cover printed over the whole front runs through the fold up to the hinge. Otherwise the fold shows cloth. */
bool book_print_covers_fold(const book_info *book);

/**
 * Paints a spine.
 * @param width  width in points, 1 to 4096
 * @param height height in points, 1 to 4096
 * @param scale  pixels per point, 0.5 to 4
 * @param pixels premultiplied BGRA without padding, lroundf(width * scale) by lroundf(height * scale) pixels
 * @return false when a string or an asset is missing, memory runs out or the size is out of range
 */
bool book_paint_spine(const book_info *book, float width, float height, float scale, uint8_t *pixels);

/** Distance from the lower edge of a spine to the upper edge of its image, in points. */
float book_spine_foot(const book_info *book, float width);

/**
 * Distance from the upper edge of a spine to the lower end of its title, in points. The note stands below that.
 * @param width  as in book_paint_spine()
 * @param height as in book_paint_spine()
 * @return 0 where the spine has no title
 */
float book_spine_title_end(const book_info *book, float width, float height);

/**
 * Paints a front without its description, which book_paint_text() delivers so that it can scroll.
 * @param width  as in book_paint_spine()
 * @param height as in book_paint_spine()
 * @param scale  as in book_paint_spine()
 * @param actions_height height of the native buttons below the text in points, 0 to height
 * @param layout  receives the places for description and buttons, may be NULL
 * @param pixels  as in book_paint_spine()
 * @return false as in book_paint_spine(), or when actions_height is out of range
 */
bool book_paint_front(const book_info *book, float width, float height, float scale, float actions_height,
                      book_layout *layout, uint8_t *pixels);

/**
 * Paints the whole description on a clear ground.
 * @param width  width of the text window from the layout; without room for a description it is 0 and there is nothing to paint
 * @param height full text height from the layout; above a sheet the height of the window, whose last line then ends in an ellipsis
 * @param scale  as in book_paint_spine()
 * @param pixels as in book_paint_spine()
 * @return false as in book_paint_spine()
 */
bool book_paint_text(const book_info *book, float width, float height, float scale, uint8_t *pixels);

/**
 * Places buttons in a row, and in further rows below it where the room is too narrow. Both labels of a button count, so
 * that its size stays the same when it is pressed. One with empty labels is round and has room for a sign. Round buttons
 * that follow each other stay together: where they do not all fit behind the others, all of them go into the next row.
 * @param layout  from book_paint_front()
 * @param labels  two labels per button, before and after pressing
 * @param count   number of buttons
 * @param buttons receives the places
 * @return BOOK_ROW_TOO_LARGE when a button is wider or all rows are higher than layout->actions. The places are valid even
 *         then: a row starts at the left edge of that room and runs over its right one, further rows run over its lower
 *         one. A host then paints the front again with more height for the buttons, shortens the labels, places fewer
 *         buttons or paints a larger front.
 */
book_row book_place_buttons(const book_layout *layout, const char *const *labels, int count, book_button *buttons);

/** Colors around the buttons as 0xRRGGBB. They are those of the podcast, except where the text stands on a paper band. */
void book_text_colors(const book_info *book, uint32_t *ground, uint32_t *ink);

/** Ground of a button on the front as 0xRRGGBB. A filled button has the color of the lettering, others a hint of it. */
uint32_t book_button_color(const book_info *book, bool filled, book_button_state state);

/**
 * Computes the motion from the place in the shelf to the place in front of it.
 * @param from   spine in the shelf
 * @param to     front in its final place
 * @param hover  current vertical scale of the spine
 * @param frames receives BOOK_FRAMES evenly spaced frames
 * @return false when a value is NaN or infinite or a size is not above 0; the frames stay as they are
 */
bool book_motion(const book_rect *from, const book_rect *to, float hover, book_frame *frames);

#endif
