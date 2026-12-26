//
//  LWShelfPlayerView.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfPlayer.h"
#import "LWShelfView.h"

@class LWLargePlayer, LWPlayerPage, LWShelfChaptersPage, LWShelfSound, LWShelfSoundPage, LWSmallPlayer;

NS_ASSUME_NONNULL_BEGIN

/**
 The spine at the right edge, which carries the color of the podcast and opens into the large player and its pages.

 It enters the shelf with the first podcast and leaves it when the listener stops. The shelf keeps it in between,
 so it lives as long as the shelf. The sound does not depend on it.
 */
@interface LWShelfPlayerView : NSView <LWShelfLevels>

/**
 Puts the player into a shelf, visible as soon as something plays.

 @param shelf    The shelf. The player takes over its `didOpen` and gives way there.
 @param player   What is heard. The view takes over its `didChange`.
 @param sound    Where it is heard. The view takes over its `didChange`.
 @param defaults Knows whether the listener wants to see the bars.
 @return The view, which the shelf keeps.
 */
- (instancetype)initWithShelf:(LWShelfView *)shelf player:(LWShelfPlayer *)player sound:(LWShelfSound *)sound
                     defaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The parts, for tests.
@property (nonatomic, readonly) LWSmallPlayer *small;
@property (nonatomic, readonly) LWLargePlayer *large;
@property (nonatomic, readonly) LWShelfSoundPage *soundPage;
@property (nonatomic, readonly) LWShelfChaptersPage *chaptersPage;

/// Whether the bars follow the sound and whether the time counts right now.
@property (nonatomic, readonly) BOOL barsMove, clockRuns;

/// Whether an episode is played, so that there is a time to go to.
@property (nonatomic, readonly) BOOL canSkip;

/// Whether there is anything to pause or to play.
@property (nonatomic, readonly) BOOL canToggleSound;

/// Changes between the small and the large player.
- (IBAction)togglePlayerSize:(nullable id)sender;

/// Opens the page for the sound or closes it.
- (IBAction)togglePlayerSoundPage:(nullable id)sender;

/// Opens the page with the chapters or closes it.
- (IBAction)togglePlayerChaptersPage:(nullable id)sender;

/// Goes one step back or ahead in an episode.
- (IBAction)skipPlayerBack:(nullable id)sender;
- (IBAction)skipPlayerAhead:(nullable id)sender;

/// Pauses or plays.
- (IBAction)togglePlayerSound:(nullable id)sender;

/// Discards what is played.
- (IBAction)stopPlayer:(nullable id)sender;

/// The commands of the player for the menu bar. They reach whichever player stands in the front window.
+ (NSMenuItem *)newMenuItem;

@end

NS_ASSUME_NONNULL_END
