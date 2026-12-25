//
//  LWLevelControl.h
//  A volume whose whole bar is the handle.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfControl.h"

NS_ASSUME_NONNULL_BEGIN

/// The height of the bar in points.
FOUNDATION_EXPORT const CGFloat LWLevelHeight;

/**
 A bar that is filled as far as its level reaches, with its name on the left and the number from 0 to 100 on the right.

 A click or a drag anywhere on it sets the level. The arrow keys and VoiceOver change it by 5.
 */
@interface LWLevelControl : LWShelfControl

/**
 A bar at zero.

 @param name What it sets. It is shown and read out.
 @return The bar without a width.
 */
- (instancetype)initWithName:(NSString *)name NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// What kind of device the bar belongs to, and its picture. Both `nil` at first, which leaves the name alone.
@property (nonatomic, copy, nullable) NSString *product;
@property (nonatomic, strong, nullable) NSImage *image;

/// The level from 0 to 1. Setting it calls nothing. Values outside are brought inside.
@property (nonatomic) double level;

/**
 Changes the level and lets the filling glide there. With reduced motion it jumps.

 The number and `level` are the new ones at once.

 @param level    From 0 to 1. Values outside are brought inside.
 @param animated Whether to glide.
 */
- (void)setLevel:(double)level animated:(BOOL)animated;

/// Called each time somebody changes the level, during a drag again and again. Used instead of `action`.
@property (nonatomic, copy, nullable) void (^change)(double level);

/// The color of the filled part and of the lettering on it. The colors of a chosen pill by default.
@property (nonatomic, strong) NSColor *fillColor, *letteringColor;

@end

NS_ASSUME_NONNULL_END
