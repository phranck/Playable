#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

NS_ASSUME_NONNULL_BEGIN
@class CPInterfaceController, CPListItem, LWArtworkLoader, LWChannelManager, LWLivePlayer, LWPodcastFavorites, LWUserManager;

/// One main queue destination for the two lists. A detached destination needs no CarPlay scene.
@protocol LWCarPlayPresenting <NSObject>
/// Current row limit per tab. Zero leaves both lists empty.
@property (nonatomic, readonly) NSUInteger maximumItemCount;
/// Point limits for the leading image. An empty size leaves the title alone.
@property (nonatomic, readonly) CGSize maximumImageSize;
/// Pixels per point on this car display. Zero means the scale is unspecified.
@property (nonatomic, readonly) CGFloat displayScale;
/**
 Replaces the contents of one tab without changing its navigation stack.
 @param items Selectable podcasts in catalog order, possibly empty.
 @param favoritesOnly `YES` updates Favorites. `NO` updates Live.
 @param title Localized message for a list with no rows.
 */
- (void)updateItems:(NSArray<CPListItem *> *)items favoritesOnly:(BOOL)favoritesOnly emptyTitle:(NSString *)title;
/// Opens the system controls once the selected podcast is playing.
- (void)showNowPlaying;
@end

/// Retain one controller per CarPlay connection. The app owns playback and catalog loading across scenes.
@interface LWCarPlayController : NSObject
/**
 Observes the shared objects on the main queue and publishes both lists immediately.
 @param catalog Unfiltered source used by the player. The caller manages its subscription.
 @param users Reports session failures before the first catalog request.
 @param favorites The iPhone catalog's selection, including pending edits.
 @param player The app's existing live session. Connecting never requests playback.
 @param artworkLoader Shared application loader or an isolated transport for offline tests.
 @param presentation Receives list changes and navigation until disconnection.
 @param selectionTimeout Positive time limit in seconds for navigation while the selected attempt is still waiting.
 @returns A controller that never starts or stops the catalog connection.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog
                    userManager:(LWUserManager *)users
                      favorites:(LWPodcastFavorites *)favorites
                         player:(LWLivePlayer *)player
                  artworkLoader:(LWArtworkLoader *)artworkLoader
                   presentation:(id<LWCarPlayPresenting>)presentation
               selectionTimeout:(NSTimeInterval)selectionTimeout;
- (instancetype)init NS_UNAVAILABLE;

/// Cancels cover subscriptions, retires row handlers and completes any outstanding tap. The shared player continues independently.
- (void)disconnect;
@end

/// The scene uses this entry point only with a connected CarPlay Audio interface.
@interface LWCarPlayController (Templates)
/**
 Installs the tab bar as the root on the main queue. Retain the result until `disconnect`.
 @param interfaceController Interface supplied by the connecting scene.
 @param catalog App-owned catalog, even when it has yet to publish its first result.
 @param users Owner of the current listener and session recovery.
 @param favorites App-owned selection shared with the iPhone.
 @param player The same player that supplies system metadata and remote controls.
 @param selectionTimeout Positive wait in seconds. Expiration ends navigation for that tap only.
 @param completion Receives `YES` after presentation or `NO` on failure, with the system error if available.
 @returns The observing controller, or `nil` if the system cannot display both tabs.
 */
+ (nullable instancetype)connectToInterfaceController:(CPInterfaceController *)interfaceController
                                             catalog:(LWChannelManager *)catalog
                                         userManager:(LWUserManager *)users
                                           favorites:(LWPodcastFavorites *)favorites
                                              player:(LWLivePlayer *)player
                                    selectionTimeout:(NSTimeInterval)selectionTimeout
                                          completion:(void (^)(BOOL success, NSError *_Nullable error))completion;
@end
NS_ASSUME_NONNULL_END
