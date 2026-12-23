#import "LWNowPlayingSession.h"
#import "LWPreshowActivityDisplay.h"

NS_ASSUME_NONNULL_BEGIN
@class LWChannelManager, LWLivePlayer, LWPodcastFavorites, LWUserManager;

/**
 Shows one favorite from its preshow to the end of the broadcast and starts it on a tap. Main thread only.

 A card begins only with a preshow and only from a recent catalog. The app hears nothing in the background, so
 every snapshot expires five minutes after the catalog last confirmed it.
 */
@interface LWPreshowActivity : NSObject
/**
 Takes over the card of an earlier launch. A card that has vanished since then does not return for its broadcast.
 @param catalog Source of the podcasts and their states.
 @param users Owner of the listener. Without one the favorites are unknown.
 @param favorites Selection shared by every display.
 @param player The app's only session. Its podcast never has a preshow card.
 @param loader Shared cover scheduler.
 @param display Destination of the card and source of its taps.
 @param directory Folder shared with the extension, or `nil` without an App Group.
 @param defaults Remembers which broadcasts are settled across launches.
 @param refresh Asks for a new catalog while a display is visible.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)users favorites:(LWPodcastFavorites *)favorites
                         player:(LWLivePlayer *)player loader:(id<LWNowPlayingCovers>)loader
                        display:(id<LWPreshowActivityDisplay>)display coverDirectory:(nullable NSURL *)directory
                       defaults:(NSUserDefaults *)defaults refresh:(dispatch_block_t)refresh;
- (instancetype)init NS_UNAVAILABLE;
/// Changes until the next loaded catalog have no known time. Call it when the app becomes visible.
- (void)awaitCatalog;
/// Longest time between a tap and its visible result, 20 seconds by default. The system allows an intent about 30.
@property (nonatomic) NSTimeInterval patience;
@end

NS_ASSUME_NONNULL_END
