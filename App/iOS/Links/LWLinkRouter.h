#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel, LWChannelManager, LWLivePlayer;

/// The window that shows what a link or notification asked for. Called on the main thread.
@protocol LWLinkPresenting <NSObject>
/**
 Opens details whatever tab, filter or query is active.
 @param channel Current podcast from the complete catalog.
 */
- (void)showPodcast:(LWChannel *)channel;
/**
 Explains why a request changed nothing about playback.
 @param text Localized sentence. It may follow `showPodcast:` immediately.
 */
- (void)showNotice:(NSString *)text;
@end

/**
 The one route for links and notifications, used on the main thread.

 A target waits until the catalog can answer, and only the latest one is kept. Playback changes only
 for a podcast that can be played, so every other outcome leaves the current stream alone.
 */
@interface LWLinkRouter : NSObject
/**
 Connects a window to the shared catalog and player without opening anything.
 @param catalog Complete catalog, possibly still waiting for its first result.
 @param player Shared playback, or `nil` for an app without a backend.
 @param presenter Window root, not retained.
 @param refresh Requests a new catalog result. Needed when a loaded catalog may be out of date.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog player:(nullable LWLivePlayer *)player
                      presenter:(id<LWLinkPresenting>)presenter refresh:(dispatch_block_t)refresh;
- (instancetype)init NS_UNAVAILABLE;
/**
 Opens the podcast a web link names.
 @param url Address supplied by the system.
 @returns `NO` for an address that names no podcast. The listener is told in that case.
 */
- (BOOL)openURL:(nullable NSURL *)url;
/**
 Opens the podcast a selected notification names, under the same rules as a link.
 @param userInfo Content of the notification.
 @returns `NO` for content that names no podcast. The listener is told in that case.
 */
- (BOOL)openNotificationUserInfo:(nullable NSDictionary *)userInfo;
@end
NS_ASSUME_NONNULL_END
