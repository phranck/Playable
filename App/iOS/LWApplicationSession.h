#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWAccountSession, LWChannelManager, LWLivePlayer, LWPodcastFavorites, LWUserManager;

/// One main-thread session serves every phone and CarPlay scene, including a car-only launch.
@interface LWApplicationSession : NSObject
/// Configures the backend once. Offline previews supply their own detached catalog.
+ (instancetype)sharedSession;
- (instancetype)init NS_UNAVAILABLE;
/**
 Creates a session without initiating playback or a network request.
 @param catalog Source of the unfiltered broadcasts for all displays.
 @param users Listener and recovery owner, already configured for a live session.
 @param player One live transport, or `nil` when the backend is unavailable.
 @param defaults Storage for pending favorites. `nil` keeps choices in memory.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)users
                         player:(nullable LWLivePlayer *)player defaults:(nullable NSUserDefaults *)defaults;
/// Shared catalog, initially waiting for the first foreground display.
@property (nonatomic, strong, readonly) LWChannelManager *catalog;
/// The same account owns all displays and their pending saves.
@property (nonatomic, strong, readonly) LWUserManager *users;
/// Created on first phone connection and retained through sheet and scene dismissal. Nil without a backend.
@property (nonatomic, strong, readonly, nullable) LWAccountSession *accountSession;
/// Shared playback and remote controls outlive individual displays.
@property (nonatomic, strong, readonly, nullable) LWLivePlayer *player;
/// Starts empty until the listener's first subscription update.
@property (nonatomic, strong, readonly) LWPodcastFavorites *favorites;
/**
 Shares one LiveQuery subscription across visible displays. Hiding a display leaves audio alone. After the last
 one the subscription continues only during playback, for the system player.
 @param visible `YES` on foreground entry, `NO` on background entry or disconnection.
 @param display Identity of the scene delegate. Repeated transitions have no effect.
 */
- (void)setVisible:(BOOL)visible forDisplay:(NSObject *)display;
/**
 Updates the catalog after a podcast changed its state while the app was hidden, which also updates the preshow
 card. A push for the number on the app icon only leads to a count. While the catalog is connected it already knows
 the change. Listener counts are not worth a request.
 @param userInfo Payload of a push. Only reports from iCloud matter.
 @param completion Called once on the main queue, always within the time the system allows.
 */
- (void)receivePush:(NSDictionary *)userInfo completion:(void (^)(UIBackgroundFetchResult result))completion;
/**
 Corrects the number on the app icon while the app is hidden. A connected catalog already keeps it current.
 @param completion Called once on the main queue, within the time the system allows, with whether the number is current.
 */
- (void)refreshBadgeWithCompletion:(void (^)(BOOL success))completion;
/// Refreshes the visible catalog after a manual retry or session recovery.
- (void)refreshCatalog;
@end
NS_ASSUME_NONNULL_END
