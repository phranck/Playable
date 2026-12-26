//
//  LWPlayerHost.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWDevice.h"
#import "LWPlayerSlot.h"
#import "LWPlayerWindow.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Holds the one device and gives it its place: in the slot of the shelf or in a window of its own.

 It lives as long as the app, so a released player goes on whilst the shelf is closed or built anew in another language.
 The device appears with the first podcast and goes when the listener stops. The sound does not depend on it.
 */
@interface LWPlayerHost : NSObject <LWShelfLevels, NSMenuItemValidation>

/**
 A device that stands nowhere until `-enterShelf:`.

 @param player   What is heard. The host takes over its `didChange`.
 @param sound    Where it is heard. The host takes over its `didChange`.
 @param defaults Remember where the device stood last.
 */
- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound defaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/**
 Gives a shelf the slot for the player and takes it from the last shelf. The host takes over its `didOpen`.

 @param shelf Has not to be in a window yet.
 */
- (void)enterShelf:(LWShelfView *)shelf;

/// Brings the window of the shelf to the screen, before the player glides back into it.
@property (nonatomic, copy, nullable) dispatch_block_t showsShelf;

/// Makes the window for the released player. Tests hand over one that nobody sees.
@property (nonatomic, copy) LWPlayerWindow *(^makesWindow)(void);

/// The free areas of all screens as `NSRect`, the main screen first.
@property (nonatomic, copy) NSArray<NSValue *> *(^screens)(void);

@property (nonatomic, readonly) LWDevice *device;
/// The place in the present shelf, empty whilst the player is released.
@property (nonatomic, readonly) LWPlayerSlot *slot;
/// The window of the released player, or `nil` before it was needed for the first time.
@property (nonatomic, readonly, nullable) LWPlayerWindow *window;

/// Whether the player stands outside of the shelf.
@property (nonatomic, readonly) BOOL isReleased;
/// Whether something is played or paused, so that there is a player at all.
@property (nonatomic, readonly) BOOL isShown;
/// Whether the player is on its way between two places.
@property (nonatomic, readonly) BOOL isGliding;
/// Whether an episode is played, so that there is a time to go to.
@property (nonatomic, readonly) BOOL canSkip;
/// Whether there is anything to pause or to play.
@property (nonatomic, readonly) BOOL canToggleSound;

/// Changes between the small and the large player. A released one behind other windows comes to the front instead.
- (IBAction)togglePlayerSize:(nullable id)sender;
/// Opens the speakers beside the player or closes them. Opening makes a small player large. A released player behind other windows
/// comes to the front and a shelf nobody sees is shown, and speakers that are open there stay open.
- (IBAction)togglePlayerSpeakers:(nullable id)sender;
/// Shows the chapters in the display or closes them.
- (IBAction)togglePlayerChapters:(nullable id)sender;
/// Goes one step back or ahead in an episode.
- (IBAction)skipPlayerBack:(nullable id)sender;
- (IBAction)skipPlayerAhead:(nullable id)sender;
/// Pauses or plays.
- (IBAction)togglePlayerSound:(nullable id)sender;
/// Discards what is played.
- (IBAction)stopPlayer:(nullable id)sender;
/// Takes the player out of the shelf or puts it back. Ignored whilst it is on its way.
- (IBAction)togglePlayerPlace:(nullable id)sender;
/// Lets the released player stay above the windows of all apps, or not any more.
- (IBAction)togglePlayerInFront:(nullable id)sender;

/// The commands of the player for the menu bar. They work with every window in front, and without any.
- (NSMenuItem *)newMenuItem;

/**
 Finds a place on a screen for a place that may be gone together with its display.

 @param corner  The upper left corner of the player.
 @param size    The size of the player.
 @param screens The free areas of all screens as `NSRect`, the main screen first.
 @return The same corner where enough of the player can be seen there, or else the nearest one that shows all of it on the main screen.
 */
+ (NSPoint)seenCorner:(NSPoint)corner size:(CGSize)size onScreens:(NSArray<NSValue *> *)screens;

@end

NS_ASSUME_NONNULL_END
