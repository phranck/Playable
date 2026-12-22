#import <UIKit/UIKit.h>
#import "LWApplicationSession.h"
#import "LWCatalogViewController.h"
#import "LWArtworkView.h"
#import "LWSettingsPreferences.h"

/// Each phone scene owns its navigation and shares playback with the other displays.
@interface LWSceneDelegate : UIResponder <UIWindowSceneDelegate>
/// Present only while this scene is connected.
@property (nonatomic, strong, nullable) UIWindow *window;
/// Explicit simulator previews never acquire the application session.
@property (nonatomic, strong, nullable) LWApplicationSession *applicationSession;
/// Phone windows follow the same preferences without changing CarPlay or an offline preview.
@property (nonatomic, strong, nullable) LWSettingsPreferences *appearance;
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
        root = [[LWCatalogViewController alloc] initWithCatalog:app.catalog userManager:app.users refresh:^{ [app refreshCatalog]; }];
        self.window.rootViewController = [root catalogTabsWithPlayer:app.player favorites:app.favorites account:app.accountSession];
    }
    [self.window makeKeyAndVisible];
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

/// A second visible scene shares any pending guest preparation.
- (void)sceneWillEnterForeground:(UIScene *)scene {
    [LWArtworkView setGrayscalePreview:NO inView:self.window];
    [self.applicationSession setVisible:YES forDisplay:self];
}

/// Screen lock leaves the player and system controls attached.
- (void)sceneDidEnterBackground:(UIScene *)scene {
    /// UIKit takes the switcher snapshot after this callback. Temporary inactivity leaves the window in color.
    if (self.appearance.grayscaleCovers) [LWArtworkView setGrayscalePreview:YES inView:self.window];
    [self.applicationSession setVisible:NO forDisplay:self];
}

/// UIKit may disconnect the scene while another display is using the same stream.
- (void)sceneDidDisconnect:(UIScene *)scene {
    [self.applicationSession setVisible:NO forDisplay:self];
    [NSNotificationCenter.defaultCenter removeObserver:self name:LWSettingsAppearanceDidChangeNotification object:self.appearance.defaults];
    self.appearance = nil;
    self.window = nil;
    self.applicationSession = nil;
}
@end
