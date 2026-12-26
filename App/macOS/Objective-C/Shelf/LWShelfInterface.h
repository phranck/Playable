//
//  LWShelfInterface.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfSource.h"

@class LWShelfCommands, LWShelfPlayer, LWShelfPlayerView, LWShelfSettings, LWShelfSound, LWShelfWindow;

NS_ASSUME_NONNULL_BEGIN

/**
 The whole interface of the app: the window with the shelf, its player, its settings and the menu bar.

 It exists from the start of the app on, also whilst no window is open, because the menu bar and the player work
 without one. After a change of language it builds everything that shows a text anew. The podcasts, the player and the
 settings stay, so nothing of that is heard. Main thread only.
 */
@interface LWShelfInterface : NSObject

/**
 Fills a window with the shelf and puts its commands into the menu bar.

 @param window   The window, not yet on screen. Its content is replaced.
 @param source   Delivers the podcasts.
 @param settings What stands in the settings.
 @param player   What is heard.
 @param sound    Where it is heard.
 @param defaults Knows whether the listener wants to see the bars.
 @return The interface, which has to be kept.
 */
- (instancetype)initWithWindow:(LWShelfWindow *)window
                        source:(id<LWShelfSource>)source
                      settings:(LWShelfSettings *)settings
                        player:(LWShelfPlayer *)player
                         sound:(LWShelfSound *)sound
                      defaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// The interface with the catalog, the account and the player of the app.
+ (instancetype)interfaceOfApp;

/// Stays the same as long as the app runs.
@property (nonatomic, readonly) LWShelfWindow *window;

/// The commands of the shelf on screen.
@property (nonatomic, readonly) LWShelfCommands *commands;

/// The player of the shelf on screen.
@property (nonatomic, readonly) LWShelfPlayerView *playerView;

/// Brings the window to the front, also a closed one and one in the Dock.
- (IBAction)show:(nullable id)sender;

/// Opens the settings.
- (IBAction)openSettings:(nullable id)sender;

/// Opens the settings with what there is to know about Playable.
- (IBAction)openAbout:(nullable id)sender;

/**
 Brings the window to the front with an open podcast.

 At a cold start or without a connection nobody knows the podcast yet. It opens as soon as it arrives, unless the
 listener did something else by then or asked for another one. A podcast missing from the loaded catalog is told in the
 window and forgotten.

 @param identifier The ID of the podcast or of any of its registrations.
 */
- (void)openPodcast:(NSString *)identifier;

@end

NS_ASSUME_NONNULL_END
