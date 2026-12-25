//
//  LWShelfPlayerView.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfPlayer.h"

@class LWLargePlayer, LWPlayer, LWShelfSound, LWShelfSoundPage, LWShelfView, LWShelfWindow, LWSmallPlayer;

NS_ASSUME_NONNULL_BEGIN

/**
 The spine at the right edge, which carries the color of the podcast and opens into the large player and its page.

 It enters the shelf with the first podcast and leaves it when the listener stops. The shelf keeps it in between,
 so it lives as long as the shelf. The sound does not depend on it.
 */
@interface LWShelfPlayerView : NSView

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

/**
 Puts a player into the shelf of a window, together with its menu.

 @param window   The window with the shelf. It keeps the player.
 @param player   The transport of the app.
 @param defaults Keeps the volume of this Mac and whether the bars show.
 @return The player, which the shelf keeps.
 */
+ (instancetype)addToWindow:(LWShelfWindow *)window player:(LWPlayer *)player defaults:(NSUserDefaults *)defaults;

/// The parts, for tests.
@property (nonatomic, readonly) LWSmallPlayer *small;
@property (nonatomic, readonly) LWLargePlayer *large;
@property (nonatomic, readonly) LWShelfSoundPage *page;

/// Whether the bars follow the sound and whether the time counts right now.
@property (nonatomic, readonly) BOOL barsMove, clockRuns;

/// Closes the page for the sound or makes the large player small. Tells whether there was anything to close.
- (BOOL)closeOneLevel;

/// Whether the large player or its page is open.
@property (nonatomic, readonly) BOOL isOpen;

/// Whether there is anything to pause or to play.
@property (nonatomic, readonly) BOOL canToggleSound;

/// Changes between the small and the large player.
- (IBAction)togglePlayerSize:(nullable id)sender;

/// Opens the page for the sound or closes it.
- (IBAction)togglePlayerSoundPage:(nullable id)sender;

/// Pauses or plays.
- (IBAction)togglePlayerSound:(nullable id)sender;

/// Discards the podcast.
- (IBAction)stopPlayer:(nullable id)sender;

/// The commands of the player for the menu bar. They reach whichever player stands in the front window.
+ (NSMenuItem *)newMenuItem;

@end

NS_ASSUME_NONNULL_END
