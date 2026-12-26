//
//  LWCoverColors.h
//  The arithmetic behind the two colors of a book.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 The two colors of a book, both sRGB as `0xRRGGBB`.

 Every pair from the functions below has a contrast of at least `LWCoverColorsMinimumContrast`.
 */
typedef struct {
    /// The color of the binding, from `0x000000` to `0xFFFFFF`.
    uint32_t ground;
    /// The color of the lettering, either white or a very dark shade of `ground`.
    uint32_t ink;
} LWCoverColors;

/// The bytes of a pixel: red, green, blue and alpha.
enum { LWCoverColorsBytesPerPixel = 4 };

/// The lowest contrast between lettering and ground, as WCAG 2 asks of text.
FOUNDATION_EXPORT const double LWCoverColorsMinimumContrast;

/**
 Takes the colors of a book from the pixels of its cover.

 The pixels are gathered into five colors in OKLab. Where at least 55 % of them are light, the book is light: white
 with a breath of the cover's own color, or that color itself where it is a pale one. The books `book_prefers_light()`
 picks are light as well, in a pale tint of their cover's color.

 Everywhere else the largest color becomes the ground. Near-white and near-black count only where they fill at
 least 70 % or no other color reaches 12 %. Otherwise the ground is the color that stands out most by area and
 colorfulness together.

 The function keeps no state. It may run on any thread, and the same pixels always give the same colors.

 @param book   The identifier the binding follows from, `LWBook.identifier`.
 @param pixels `LWCoverColorsBytesPerPixel` bytes for each pixel in sRGB, multiplied by alpha.
 @param count  The number of pixels, at least `0`.
 @param colors Receives the colors. Unchanged where the answer is `NO`.
 @return `NO` where no pixel is at least half opaque, so there is nothing to take a color from.
 */
FOUNDATION_EXPORT BOOL LWCoverColorsFromPixels(NSString *book, const uint8_t *pixels, size_t count, LWCoverColors *colors);

/**
 Derives the colors of a book without a cover from its name.

 Only the hue follows from the name, so these books are equally muted, and equally light except for those
 `book_prefers_light()` picks. A name gives the same colors on every launch and every device, however its accents
 are encoded.

 @param book The identifier the binding follows from, `LWBook.identifier`.
 @param name The name of the podcast. An empty name has a color as well.
 @return The colors.
 */
FOUNDATION_EXPORT LWCoverColors LWCoverColorsFromName(NSString *book, NSString *name);

/**
 Mixes two colors in OKLab, as `color-mix(in oklab)` does on the web.

 @param color The color to add, sRGB as `0xRRGGBB`.
 @param base  The color it is added to.
 @param share How much of `color` there is, from `0` to `1`.
 @return The mixture.
 */
FOUNDATION_EXPORT uint32_t LWCoverColorsMix(uint32_t color, uint32_t base, double share);

/**
 The contrast between two colors after WCAG 2.

 @param first  One color, sRGB as `0xRRGGBB`.
 @param second The other color. The order makes no difference.
 @return From `1` for equal colors to `21` for black and white.
 */
FOUNDATION_EXPORT double LWCoverColorsContrast(uint32_t first, uint32_t second);

/**
 Puts colors into the order of a rainbow, from red to violet and pink. The grays follow, from light to dark.

 @param first  One color, sRGB as `0xRRGGBB`.
 @param second The other color.
 @return `NSOrderedSame` only for equal colors.
 */
FOUNDATION_EXPORT NSComparisonResult LWCoverColorsCompare(uint32_t first, uint32_t second);

NS_ASSUME_NONNULL_END
