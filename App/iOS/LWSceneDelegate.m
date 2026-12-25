#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import "LWAppLanguage.h"
#import "LWApplicationSession.h"
#import "LWCatalogViewController.h"
#import "LWLinkRouter.h"
#import "LWNotificationResponder.h"
#import "LWSettingsPreferences.h"
#import "LWUserManager.h"

/// Each phone scene owns its navigation and shares playback with the other displays.
@interface LWSceneDelegate : UIResponder <UIWindowSceneDelegate>
/// Present only while this scene is connected.
@property (nonatomic, strong, nullable) UIWindow *window;
/// Explicit simulator previews never acquire the application session.
@property (nonatomic, strong, nullable) LWApplicationSession *applicationSession;
/// Phone windows follow the same preferences without changing CarPlay or an offline preview.
@property (nonatomic, strong, nullable) LWSettingsPreferences *appearance;
/// Opens links and notifications in this window. Absent for an offline preview.
@property (nonatomic, strong, nullable) LWLinkRouter *links;
@end

@implementation LWSceneDelegate

/**
 Builds the phone UI without interrupting playback started from CarPlay.
 @param scene Connecting phone window scene. Other roles use their own delegates.
 @param session UIKit's persistent scene identity.
 @param connectionOptions Launch context for this window.
 */
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    /// Only explicit previews supply a detached root.
    LWCatalogViewController *root = nil;
#if DEBUG && TARGET_OS_SIMULATOR
    root = [LWCatalogViewController previewIfRequested];
#endif
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    if (root) {
        self.window.rootViewController = root.catalogTabs;
    } else {
        /// A retry belongs to the session, even if another display becomes visible first.
        LWApplicationSession *app = LWApplicationSession.sharedSession;
        self.applicationSession = app;
        self.appearance = [[LWSettingsPreferences alloc] initWithDefaults:NSUserDefaults.standardUserDefaults];
        self.window.overrideUserInterfaceStyle = self.appearance.interfaceStyle;
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appearanceChanged:)
                                                  name:LWSettingsAppearanceDidChangeNotification object:self.appearance.defaults];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(languageChanged:)
                                                  name:LWSettingsLanguageDidChangeNotification object:self.appearance.defaults];
        root = [[LWCatalogViewController alloc] initWithCatalog:app.catalog userManager:app.users refresh:^{ [app refreshCatalog]; }];
        self.window.rootViewController = [root catalogTabsWithPlayer:app.player favorites:app.favorites account:app.accountSession];
        self.links = [[LWLinkRouter alloc] initWithCatalog:app.catalog player:app.player
                                                presenter:(id<LWLinkPresenting>)self.window.rootViewController refresh:^{
            /// A failed guest save blocks every refresh until it is retried.
            if (app.users.sessionRecoveryError) [app.users retrySessionRecovery];
            else [app refreshCatalog];
        }];
    }
    [self.window makeKeyAndVisible];
    /// A cold launch delivers its link here and nowhere else.
    for (NSUserActivity *activity in connectionOptions.userActivities) [self scene:scene continueUserActivity:activity];
    if (!self.links) return;
    /// The notification center may deliver the same response before or after this scene, so one object opens both.
    LWNotificationResponder *responder = LWNotificationResponder.sharedResponder;
    responder.links = self.links;
    if (connectionOptions.notificationResponse) [responder openResponse:connectionOptions.notificationResponse];
}

/**
 Opens a web link the system assigned to this app, at launch or while it is running.
 @param scene Window chosen by UIKit.
 @param userActivity Only web browsing carries a podcast link.
 */
- (void)scene:(UIScene *)scene continueUserActivity:(NSUserActivity *)userActivity {
    if ([userActivity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb]) [self.links openURL:userActivity.webpageURL];
}

/**
 Applies a theme change to the presenting phone window as well as its navigation stacks.
 @param note Main queue change from this window's defaults domain.
 */
- (void)appearanceChanged:(NSNotification *)note {
    /// Player and cover choices do not require a transition of the entire window.
    UIUserInterfaceStyle style = self.appearance.interfaceStyle;
    if (self.window.overrideUserInterfaceStyle == style) return;
    LWCrossfade(self.window.rootViewController.viewIfLoaded);
    self.window.overrideUserInterfaceStyle = style;
}

/**
 Shows the chosen language at once. The player and the catalog belong to the session and are not touched.
 @param note Main queue change from this window's defaults domain.
 */
- (void)languageChanged:(NSNotification *)note {
    /// The page that made the choice is replaced, so it finishes handling the tap first.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.window) return;
        [LWAppLanguage useLanguages:self.appearance.effectiveLanguages inBundle:NSBundle.mainBundle];
        [LWCatalogViewController reloadLanguageInTabs:(UITabBarController *)self.window.rootViewController];
    });
}

/// A second visible scene shares any pending guest preparation. Selected notifications open in the latest window.
- (void)sceneWillEnterForeground:(UIScene *)scene {
    [self.applicationSession setVisible:YES forDisplay:self];
    if (self.links) LWNotificationResponder.sharedResponder.links = self.links;
}

/// Screen lock leaves the player and system controls attached.
- (void)sceneDidEnterBackground:(UIScene *)scene {
    [self.applicationSession setVisible:NO forDisplay:self];
}

/// UIKit may disconnect the scene while another display is using the same stream.
- (void)sceneDidDisconnect:(UIScene *)scene {
    [self.applicationSession setVisible:NO forDisplay:self];
    for (NSNotificationName name in @[LWSettingsAppearanceDidChangeNotification, LWSettingsLanguageDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter removeObserver:self name:name object:self.appearance.defaults];
    }
    self.appearance = nil;
    self.links = nil;
    self.window = nil;
    self.applicationSession = nil;
}
@end
