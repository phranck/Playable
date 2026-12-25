//
//  LWShelfLettering.h
//  One line of text that stands exactly where the eye expects it.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// The weight 650 of San Francisco, in which names and buttons are set.
FOUNDATION_EXPORT const NSFontWeight LWShelfStrongWeight;

/**
 A line measured by what is seen of it and not by the room its font reserves.

 Its height is that of its capital letters and its width that of its ink. Centered by these two it also looks centered.
 */
@interface LWShelfLettering : NSObject

/**
 A line of text.

 @param text  The text.
 @param font  Its font.
 @param limit The greatest width in points. A longer text ends in three dots.
 @return The line.
 */
- (instancetype)initWithText:(NSString *)text font:(NSFont *)font limit:(CGFloat)limit NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// The letters that lie on a yellow ground because somebody searched for them. An empty range, as at first, marks none.
@property (nonatomic) NSRange markedRange;

/// The width of the ink in points.
@property (nonatomic, readonly) CGFloat width;

/**
 Draws the line into the current flipped view.

 @param left   Where the ink begins.
 @param middle Where the middle of the capital letters lies. The line then stands on the nearest pixel.
 @param color  Its color.
 */
- (void)drawAtLeft:(CGFloat)left middle:(CGFloat)middle color:(NSColor *)color;

@end

NS_ASSUME_NONNULL_END
