#import "LWBroadcastCloud.h"

NS_ASSUME_NONNULL_BEGIN
@class LWChannelManager, LWPodcastFavorites, LWUserManager;

/**
 Asks iCloud for a push whenever a followed podcast starts a broadcast, and for a silent one whenever any broadcast
 starts or ends. The pushes also reach a closed app.

 The subscriptions belong to the iCloud account, so another device can depend on the same ones. A device that needs no
 push at all therefore leaves them in iCloud and only ends its own delivery. Main thread only.
 */
@interface LWBroadcastSubscriptions : NSObject
/**
 Follows the listener's selection. Nothing is requested before the first update.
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
/**
 Called with whether this device needs pushes, after every update and every change of the selection. Not called while the
 selection is unknown and decides the answer. If subscriptions from an earlier selection have to go first, `YES` follows
 after that attempt, so that they announce nothing.
 */
@property (nonatomic, copy, nullable) void (^didDecide)(BOOL needed);
/**
 Compares the subscriptions again, also with the same values.
 @param wanted Whether the listener allows and wants announcements of followed podcasts.
 @param counting Whether the listener allows the number on the app icon.
 */
- (void)updateWanted:(BOOL)wanted counting:(BOOL)counting;
/**
 Recognizes the silent push that only asks for a new count.
 @param identifier Subscription a push belongs to, if there is one.
 @returns `YES` for the subscription to every broadcast.
 */
+ (BOOL)isCountSubscription:(nullable NSString *)identifier;
@end
NS_ASSUME_NONNULL_END
