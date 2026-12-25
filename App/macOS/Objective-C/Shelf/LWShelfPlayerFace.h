//
//  LWShelfPlayerFace.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"
#import "LWShelfPlayer.h"

@class LWPillButton;

NS_ASSUME_NONNULL_BEGIN

/// The edge of the cover in the small player, in points.
FOUNDATION_EXPORT const CGFloat LWSmallCoverEdge;

/// The height of the controls below the cover of the large player together with their margins, in points.
FOUNDATION_EXPORT const CGFloat LWLargeControlsHeight;

/**
 What the small and the large player have in common: a cover to press, a round button, a full band and the time.

 The cover itself is not in here, because one and the same grows from the small into the large form. The ground
 shines through. A drag on a free area moves the window.
 */
@interface LWShelfPlayerFace : NSView

/**
 A face without a size.

 @param player What it shows and controls.
 @return The face. `-refresh` fills it.
 */
- (instancetype)initWithPlayer:(LWShelfPlayer *)player NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

@property (nonatomic, readonly) LWShelfPlayer *player;

/// Lies over the cover and changes the size of the player.
@property (nonatomic, readonly) LWShelfHotspot *cover;

/// Pauses and plays.
@property (nonatomic, readonly) LWPillButton *button;

/// Takes over where the listener has to ask for a new attempt.
@property (nonatomic, readonly) LWPillButton *retry;

/// The time, or why nothing is heard.
@property (nonatomic, readonly) NSTextField *status;

/// The podcast's own colors.
@property (nonatomic, readonly) NSColor *ground, *ink;

/**
 Changes the colors.

 @param ground The color below everything.
 @param ink    The color of the lettering.
 */
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink NS_REQUIRES_SUPER;

/// Shows the state of the player.
- (void)refresh NS_REQUIRES_SUPER;

/// Shows only the time that went on.
- (void)refreshTime;

@end

/// The spine at the right edge.
@interface LWSmallPlayer : LWShelfPlayerFace
@end

/// Everything the podcast has to say, with the way to the page for the sound.
@interface LWLargePlayer : LWShelfPlayerFace

/// Opens and closes the page for the sound.
@property (nonatomic, readonly) LWPillButton *soundButton;

/// Discards the podcast.
@property (nonatomic, readonly) LWPillButton *stopButton;

/// Where the cover lies. Empty as long as a page has its place.
@property (nonatomic, readonly) CGRect coverPlace;

/// Where the controls begin, together with the room above them.
@property (nonatomic, readonly) CGFloat controlsTop;

/// Whether a page lies where the cover would be. The controls then stand at the lower edge.
@property (nonatomic) BOOL givesCoverPlaceAway;

/// Whether there are bars for the loudness at all. Without them the name takes their place. `YES` until told otherwise.
@property (nonatomic) BOOL showsBars;

/**
 Shows the loudness.

 @param bands From low to high, each from 0 to 1, or `nil` for bars that stand still.
 */
- (void)showLevels:(nullable NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
