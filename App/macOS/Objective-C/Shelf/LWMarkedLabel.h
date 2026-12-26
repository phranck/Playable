//
//  LWMarkedLabel.h
//  A line that is painted once and in which found letters are marked.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 A line for the cells that scroll. It lays a yellow ground below the letters somebody searched for.

 It looks like any other label of the shelf, but shows a finished picture, which every line shares that looks the same. The pictures last
 used are kept, so a podcast that comes back into sight needs no painting. VoiceOver passes it over, because the cell tells its text.
 */
@interface LWMarkedLabel : NSView

/**
 An empty line that is cut off at its end where it finds no room.

 @param size   The size of the letters in points.
 @param weight The weight of the letters.
 @param color  The color of the letters.
 @return The line.
 */
+ (instancetype)shelfLabelWithSize:(CGFloat)size weight:(NSFontWeight)weight color:(NSColor *)color;

/// The text. Another one has no marks.
@property (nonatomic, copy) NSString *stringValue;

/// Which letters are marked. An empty range, as at first, marks none.
@property (nonatomic) NSRange markedRange;

/**
 Puts the letters at a place, like `placeAtLeft:top:width:` of any other label.

 @param left  Where the letters begin.
 @param top   The upper edge.
 @param width The room for the letters.
 @return The lower edge.
 */
- (CGFloat)placeAtLeft:(CGFloat)left top:(CGFloat)top width:(CGFloat)width;

@end

NS_ASSUME_NONNULL_END
