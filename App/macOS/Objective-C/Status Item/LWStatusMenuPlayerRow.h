//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

@class LWChannel;

/**
 What is playing, small enough to sit in the menu bar panel: the cover, the sound as it goes, and the
 two controls that matter away from the window.

 It follows the player rather than being told: what it shows and what its play button reads are asked of
 the shared player, so starting a podcast in the window shows here and the other way round.
 */
@interface LWStatusMenuPlayerRow : NSView

/**
 A mini player for the podcast now playing.

 @param channel What is playing.
 @return The row, ready to go into a card.
 */
+ (nonnull instancetype)rowForChannel:(nonnull LWChannel *)channel;

/// The panel retains its content while ordered out. Only a visible row needs spectrum samples.
@property (nonatomic) BOOL panelVisible;

@end

/// How tall the mini player stands, which is what the card it sits in is measured by.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuPlayerRowHeight;

/// The edge of one of the two controls.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuPlayerControlEdgeLength;

/// What stands between the cover, the sound and the controls. The two controls keep half of it.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuPlayerRowSpacing;

/// How wide a bar of the sound is.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuPlayerBarWidth;

/// How far the bars stay away from the top and the bottom of the row.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuPlayerBarInset;

/// How firmly the color of the player lies on its card.
FOUNDATION_EXPORT const CGFloat kLWStatusMenuPlayerWashOpacity;
