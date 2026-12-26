//
//  LWPlayerBand.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"
#import "LWShelfPlayer.h"

NS_ASSUME_NONNULL_BEGIN

/// The thickness of the band in points. The area that takes a click is larger.
FOUNDATION_EXPORT const CGFloat LWPlayerBandThickness;

/**
 How far an episode is heard, divided by its chapters.

 A click or a drag anywhere on it goes on from there. The arrow keys and VoiceOver go one step back or ahead. A
 broadcast has no end to count to, so its band is full as long as something is heard and takes no click.
 */
@interface LWPlayerBand : LWShelfHotspot

/**
 A band without a size.

 @param player     What it shows and controls.
 @param isVertical Whether it runs from top to bottom instead of from left to right.
 @return The band. `-refresh` fills it.
 */
- (instancetype)initWithPlayer:(LWShelfPlayer *)player vertical:(BOOL)isVertical NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The color of what was heard. The rest is a pale one of it.
@property (nonatomic, strong) NSColor *ink;

/// Whether a click goes somewhere.
@property (nonatomic, readonly) BOOL canJump;

/// How much of it is filled, from 0 to 1.
@property (nonatomic, readonly) double heard;

/// Where its parts begin, from 0 to 1. The first one always begins at 0.
@property (nonatomic, copy, readonly) NSArray<NSNumber *> *parts;

/// Shows the state of the player.
- (void)refresh;

@end

NS_ASSUME_NONNULL_END
