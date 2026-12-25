//
//  NSTextField+Shelf.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface NSTextField (Shelf)

/**
 A text inside a sheet that cannot be edited.

 @param size   The size of its letters in points.
 @param weight Their weight.
 @param color  Its color.
 @return An empty line that ends in three dots where the room ends.
 */
+ (instancetype)shelfLabelWithSize:(CGFloat)size weight:(NSFontWeight)weight color:(NSColor *)color;

/**
 A text inside a sheet that takes as many lines as it needs.

 @param size  The size of its letters in points.
 @param color Its color.
 @return An empty text.
 */
+ (instancetype)shelfTextWithSize:(CGFloat)size color:(NSColor *)color;

/**
 The large title of a sheet, already at its place.

 @param text The title.
 @return The painted title. VoiceOver reads an `LWShelfHeading` above it instead.
 */
+ (instancetype)shelfHeadlineWithText:(NSString *)text;

/**
 Places the text so that its letters, and not its frame, begin at a point.

 @param left  Where the letters begin.
 @param top   The upper edge of the first line.
 @param width The room for the letters.
 @return The lower edge.
 */
- (CGFloat)placeAtLeft:(CGFloat)left top:(CGFloat)top width:(CGFloat)width;

@end

NS_ASSUME_NONNULL_END
