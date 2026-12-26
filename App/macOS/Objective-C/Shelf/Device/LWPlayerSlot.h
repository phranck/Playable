//
//  LWPlayerSlot.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfView.h"

NS_ASSUME_NONNULL_BEGIN

/// The gap around the player in its slot.
static const CGFloat LWSlotGap = 6;

/**
 The hole in the shelf the player stands in.

 It lies over the whole shelf, so that the player can move in front of everything, and lets every click beside the hole through.
 The hole is as wide as it ever gets and glides together with the right rail.
 */
@interface LWPlayerSlot : NSView <LWShelfLevels>

/// Knows what Escape closes in the player.
@property (nonatomic, weak, nullable) id<LWShelfLevels> levels;

/// Called after the shelf changed the room for the player, with the room and whether that is a motion.
@property (nonatomic, copy, nullable) void (^roomDidChange)(CGRect room, BOOL isAnimated);
/// Called after the slot came into a window or left it.
@property (nonatomic, copy, nullable) dispatch_block_t windowDidChange;

/**
 The place of the player's front plate at the right edge.

 @param width The width of the plate.
 @return Its place, measured from the top left.
 */
- (CGRect)placeForWidth:(CGFloat)width;

@end

NS_ASSUME_NONNULL_END
