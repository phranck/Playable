#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWAccountSession, LWChannelManager, LWUserManager, LWChannel, LWPodcastFavorites, LWLivePlayer;

/// Shared iPhone transition policy. The destination is always committed synchronously.
typedef NS_ENUM(NSInteger, LWViewMotion) {
    /// Detached views and nonanimated UIKit updates apply immediately.
    LWViewMotionNone,
    /// Reduce Motion permits only a short dissolve in place.
    LWViewMotionFade,
    /// Visible views may also move to explain the change.
    LWViewMotionMove
};

/**
 Reads the current accessibility preference for each change.
 @param view Surface about to change.
 @returns The most motion allowed for this update.
 */
FOUNDATION_EXPORT LWViewMotion LWMotionForView(UIView *view);

/**
 Dissolves the next visible content change in place without delaying interaction.
 @param view Smallest stable container of the changed content. Detached views update immediately.
 */
FOUNDATION_EXPORT void LWCrossfade(UIView *view);

/**
 Supplies only actions the current app can perform. The catalog requests a new action when the podcast changes.
 @param channel The current podcast from the shared catalog.
 @returns A configured action or `nil` if unavailable.
 */
typedef UIAction *_Nullable (^LWPodcastActionProvider)(LWChannel *channel);

/// The application session owns loading and session recovery. This controller presents the last published catalog.
@interface LWCatalogViewController : UIViewController

/**
 Opens the unfiltered catalog, including any result delivered before the view appears.
 @param catalog Source of the ordered sections and fetch notifications.
 @param userManager Owner of the current listener's subscriptions.
 @param refresh Starts a refresh through the scene. The manager publishes its outcome on the main queue.
 @returns A navigation root with independent filter and scroll state.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)userManager refresh:(dispatch_block_t)refresh;

/**
 Creates a catalog with an explicit preference store.
 @param catalog Source of the ordered sections and fetch notifications.
 @param userManager Owner of the current listener's subscriptions.
 @param defaults Sort order, collapsed sections and pending choices, or `nil` for a transient preview.
 @param refresh Starts a manual retry through the scene.
 @returns A navigation root with independent filter and scroll state.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)userManager defaults:(nullable NSUserDefaults *)defaults refresh:(dispatch_block_t)refresh;

/// Optional playback action for playable channels. Defaults to `nil` until the scene supplies a player.
@property (nonatomic, copy, nullable) LWPodcastActionProvider listenAction;
/// Shared main queue selection and save result for this tab and the player. Installed by `catalogTabs`.
@property (nonatomic, readonly, nullable) LWPodcastFavorites *favorites;

/**
 Rebuilds all pages after `LWAppLanguage` changed. Filter, query, reading position, open details and playback continue.
 @param tabs Root created by one of the methods below. An open language page is replaced in place.
 */
+ (void)reloadLanguageInTabs:(UITabBarController *)tabs;

/**
 Installs this page and two independent navigation stacks over the same session and catalog.
 @returns The scene root. Create it once before displaying the catalog.
 */
- (UITabBarController *)catalogTabs;

/**
 Installs playback actions before building the stacks, then shares their favorites with both player layouts.
 @param player Scene session or `nil` when playback is unavailable.
 @returns The scene root with one compact player across all navigation stacks when configured.
 */
- (UITabBarController *)catalogTabsWithPlayer:(nullable LWLivePlayer *)player;
/**
 Installs the application session before any tab creates a view or handles a user action.
 @param player Live transport shared with CarPlay, or `nil` for an unconfigured app.
 @param favorites Application selection, including any edits made before this scene connected.
 @param account Shared phone account, or `nil` for an offline scene without account actions.
 @returns A new set of navigation stacks for this phone scene only.
 */
- (UITabBarController *)catalogTabsWithPlayer:(nullable LWLivePlayer *)player favorites:(LWPodcastFavorites *)favorites account:(nullable LWAccountSession *)account;

/// Ends a pending attempt if session preparation fails before the catalog can publish a result.
- (void)loadingFailed;

@end

#if DEBUG && TARGET_OS_SIMULATOR
/// Explicit offline previews exist only in the simulator's Debug configuration.
@interface LWCatalogViewController (Preview)
/// Returns an isolated catalog for an explicit `-LWCatalogPreview` launch argument, otherwise `nil`.
+ (nullable instancetype)previewIfRequested;
@end
#endif
NS_ASSUME_NONNULL_END
