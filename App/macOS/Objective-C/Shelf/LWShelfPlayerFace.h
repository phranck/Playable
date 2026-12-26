//
//  LWShelfPlayerFace.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"
#import "LWShelfPlayer.h"

@class LWPillButton, LWPlayerBand;

NS_ASSUME_NONNULL_BEGIN

/// The edge of the cover in the small player, in points.
FOUNDATION_EXPORT const CGFloat LWSmallCoverEdge;

/// The height of the controls below the cover of the large player together with their margins, in points.
FOUNDATION_EXPORT const CGFloat LWLargeControlsHeight;

/**
 What the small and the large player have in common: a cover to press, a round button, a band and the time.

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

/// How far it is heard.
@property (nonatomic, readonly) LWPlayerBand *band;

/// The time or the name of the podcast, or why nothing is heard.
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

/// Everything the podcast has to say, with the ways to its pages.
@interface LWLargePlayer : LWShelfPlayerFace

/// Open and close a page. The one for the chapters is hidden where there are none.
@property (nonatomic, readonly) LWPillButton *chaptersButton, *soundButton;

/// Go one step back or ahead. Hidden for a broadcast.
@property (nonatomic, readonly) LWPillButton *backButton, *aheadButton;

/// What stands below the band: the time or "Live", the chapter, and what is left or who listens.
@property (nonatomic, readonly) NSTextField *leftNote, *middleNote, *rightNote;

/// Discards the podcast.
@property (nonatomic, readonly) LWPillButton *stopButton;

/// Where the cover lies. Empty as long as a page has its place.
@property (nonatomic, readonly) CGRect coverPlace;

/// Where the controls begin, together with the room above them.
@property (nonatomic, readonly) CGFloat controlsTop;

/// Whether a page lies where the cover would be. The controls then stand at the lower edge.
@property (nonatomic) BOOL givesCoverPlaceAway;

/// Whether there are bars for the loudness at all. Without them the name takes their place. `YES` until told otherwise.
/// An episode has its two steps there instead.
@property (nonatomic) BOOL showsBars;

/// Whether the loudness is shown right now, so that somebody has to deliver it.
@property (nonatomic, readonly) BOOL needsLevels;

/**
 Shows the loudness.

 @param bands From low to high, each from 0 to 1, or `nil` for bars that stand still.
 */
- (void)showLevels:(nullable NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
