//
//  LWShelfPictures.h
//  Paints everything in the shelf window that is not a book.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// The signs on the round buttons.
typedef NS_ENUM(NSInteger, LWShelfSign) {
    LWShelfSignPlay,
    LWShelfSignPause,
    LWShelfSignSearch,
    LWShelfSignSettings,
    LWShelfSignPlus
};

/**
 Finished pictures for layers.

 Every method answers with a `CGImageRef` and paints with the colors of the current drawing appearance. A
 picture is painted once and then only moved or stretched.
 */
@interface LWShelfPictures : NSObject

/**
 Whatever a block paints.

 @param size  The size of the picture in points.
 @param scale Pixels per point.
 @param paint Paints into the current graphics context, which counts from the upper left corner in points.
 @return The picture.
 */
+ (id)pictureWithSize:(CGSize)size scale:(CGFloat)scale paint:(NS_NOESCAPE dispatch_block_t)paint;

/**
 The ground of a fixed spine with its grain, its edges, its light and its shadows.

 @param size  The size of the spine in points.
 @param scale Pixels per point.
 @return The picture.
 */
+ (id)spineWithSize:(CGSize)size scale:(CGFloat)scale;

/**
 The light, the shadows and the edges of a fixed spine without its color, for a spine that changes its width.

 @param height Its height in points.
 @param side   `NSRectEdgeMinX` for the left end, 13 points wide, or `NSRectEdgeMaxX` for the right one, 12 points wide.
 @param scale  Pixels per point.
 @return The picture.
 */
+ (id)spineEdgeWithHeight:(CGFloat)height side:(NSRectEdge)side scale:(CGFloat)scale;

/**
 The shadows at the upper and the lower end of a spine without its color.

 @param height Its height in points.
 @param scale  Pixels per point.
 @return A narrow picture that is stretched to the width of the spine.
 */
+ (id)spineEndsWithHeight:(CGFloat)height scale:(CGFloat)scale;

/// The fine gray grain of the fixed spines, repeated by itself as the color of a layer.
@property (class, nonatomic, readonly) NSColor *grain;

/**
 The ground of a spine in a color of its own.

 @param size  The size of the spine in points.
 @param color Its color.
 @param scale Pixels per point.
 @return The picture.
 */
+ (id)spineWithSize:(CGSize)size color:(NSColor *)color scale:(CGFloat)scale;

/**
 A perforated rail of aluminum.

 @param height Its height in points.
 @param scale  Pixels per point.
 @return The picture, as wide as a rail.
 */
+ (id)railWithHeight:(CGFloat)height scale:(CGFloat)scale;

/**
 The floor below the books together with the shadow it throws upward, 3 points of it.

 @param scale Pixels per point.
 @return A narrow picture that is stretched to the width of the shelf.
 */
+ (id)floorWithScale:(CGFloat)scale;

/**
 Tells where the picture of the floor belongs.

 @param bottom The lower edge of the books, in points.
 @param width  The width of the floor.
 @return The place of the picture together with its shadow.
 */
+ (CGRect)frameOfFloorBelow:(CGFloat)bottom width:(CGFloat)width;

/**
 A shadow that runs out from left to right.

 @param width    Its width in points.
 @param strength Its darkness at the left edge, from 0 to 1.
 @param scale    Pixels per point.
 @return A low picture that is stretched to the height it is needed in.
 */
+ (id)shadowWithWidth:(CGFloat)width strength:(CGFloat)strength scale:(CGFloat)scale;

/// The soft shadows a book throws on the wall to its lower right: a narrow one and a wide one. It is stretched to the size of the book.
@property (class, nonatomic, readonly) id bookShadow;

/// The part of `bookShadow` that is stretched, for `contentsCenter`.
@property (class, nonatomic, readonly) CGRect middleOfBookShadow;

/**
 Tells where the shadow of a book lies.

 @param size The size of the book in points.
 @return The frame of `bookShadow`, counted from the upper left corner of the book.
 */
+ (CGRect)frameOfShadowOfBook:(CGSize)size;

/**
 One line of text.

 @param text     The text.
 @param font     Its font.
 @param tracking The distance added between the letters, in points.
 @param color    Its color.
 @param upright  `YES` for a line that runs from top to bottom.
 @param limit    The greatest length in points. A longer text ends in three dots.
 @param scale    Pixels per point.
 @return The picture, exactly as large as the line.
 */
+ (id)lineWithText:(NSString *)text
              font:(NSFont *)font
          tracking:(CGFloat)tracking
             color:(NSColor *)color
           upright:(BOOL)upright
             limit:(CGFloat)limit
             scale:(CGFloat)scale;

/**
 A sign for a round button.

 @param sign  The sign.
 @param color Its color.
 @param scale Pixels per point.
 @return The picture, 22 points wide and high, or 30 for the two that skip.
 */
+ (id)sign:(LWShelfSign)sign color:(NSColor *)color scale:(CGFloat)scale;

/**
 A cover that has lost half of its color, for a podcast that is only offered.

 @param cover A `CGImageRef`.
 @return The picture with as many pixels as the cover.
 */
+ (id)paleCover:(id)cover;

/**
 The size of a picture from this class.

 @param picture A `CGImageRef`.
 @param scale   The scale it was painted with.
 @return Its size in points.
 */
+ (CGSize)sizeOfPicture:(id)picture scale:(CGFloat)scale;

@end

NS_ASSUME_NONNULL_END
