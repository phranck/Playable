#import <UIKit/UIKit.h>
#import "LWApplicationSession.h"
#import "LWCatalogViewController.h"

/// Each phone scene owns its navigation and shares playback with the other displays.
@interface LWSceneDelegate : UIResponder <UIWindowSceneDelegate>
/// Present only while this scene is connected.
@property (nonatomic, strong, nullable) UIWindow *window;
/// Explicit simulator previews never acquire the application session.
@property (nonatomic, strong, nullable) LWApplicationSession *applicationSession;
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
        root = [[LWCatalogViewController alloc] initWithCatalog:app.catalog userManager:app.users refresh:^{ [app refreshCatalog]; }];
        self.window.rootViewController = [root catalogTabsWithPlayer:app.player favorites:app.favorites];
    }
    [self.window makeKeyAndVisible];
}

/// A second visible scene shares any pending guest preparation.
- (void)sceneWillEnterForeground:(UIScene *)scene {
    [self.applicationSession setVisible:YES forDisplay:self];
}

/// Screen lock leaves the player and system controls attached.
- (void)sceneDidEnterBackground:(UIScene *)scene {
    [self.applicationSession setVisible:NO forDisplay:self];
}

/// UIKit may disconnect the scene while another display is using the same stream.
- (void)sceneDidDisconnect:(UIScene *)scene {
    [self.applicationSession setVisible:NO forDisplay:self];
    self.window = nil;
    self.applicationSession = nil;
}
@end
