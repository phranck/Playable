//
//  LWShelfPlayerFace.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"
#import "LWShelfPlayer.h"

@class LWPillButton, LWPlayerAnalyzer, LWPlayerBand, LWScrollingLabel;

NS_ASSUME_NONNULL_BEGIN

/// The edge of the cover in the small player, in points.
FOUNDATION_EXPORT const CGFloat LWSmallCoverEdge;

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

/// The spine at the right edge. A click anywhere opens the large player, except on a button and where the band jumps.
@interface LWSmallPlayer : LWShelfPlayerFace

/// Takes the clicks for the whole player and carries out the action of the cover. The keyboard and VoiceOver know only the cover.
@property (nonatomic, readonly) LWShelfHotspot *surface;

@end

/// Everything the podcast has to say, with the ways to its pages.
@interface LWLargePlayer : LWShelfPlayerFace

/// The name of the podcast or the title of the episode. One too long for its line travels.
@property (nonatomic, readonly) LWScrollingLabel *title;

/// Whether nothing may move by itself. A long title then ends in an ellipsis, and a new number of listeners is just there.
@property (nonatomic) BOOL standsStill;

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

/// The bars for the loudness. They stand on the band. Whoever owns the player feeds them and gives them an action.
@property (nonatomic, readonly) LWPlayerAnalyzer *analyzer;

/// Whether there are bars for the loudness at all. Without them the cover and the controls take their place. `YES` until
/// told otherwise.
@property (nonatomic) BOOL showsBars;

/**
 Tells how large the cover can be above the controls.

 @param height The height of the player in points.
 @return The edge of the cover in points.
 */
- (CGFloat)coverEdgeInHeight:(CGFloat)height;

@end

NS_ASSUME_NONNULL_END
