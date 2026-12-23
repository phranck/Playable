#import "LWBroadcastCloud.h"

NS_ASSUME_NONNULL_BEGIN
@class LWChannelManager, LWPodcastFavorites, LWUserManager;

/**
 Asks iCloud for a push whenever a followed podcast starts a broadcast. The pushes also reach a closed app.
 Main thread only.
 */
@interface LWBroadcastSubscriptions : NSObject
/**
 Follows the listener's selection. Nothing is requested before `wanted` was set.
 @param catalog Knows which registrations form one podcast.
 @param users Owner of the listener. Without one the selection is unknown.
 @param favorites Followed podcasts.
 @param store Keeps the subscriptions.
 @param server Server the podcasts belong to.
 @param defaults Remembers which subscriptions this device created.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)users favorites:(LWPodcastFavorites *)favorites
                          store:(id<LWBroadcastStoring>)store server:(NSString *)server defaults:(NSUserDefaults *)defaults;
- (instancetype)init NS_UNAVAILABLE;
/// Whether the listener allows and wants pushes. Setting it compares the subscriptions again, also with the same value.
@property (nonatomic) BOOL wanted;
@end
NS_ASSUME_NONNULL_END
