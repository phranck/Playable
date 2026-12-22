#import <UIKit/UIKit.h>
#import "LWUserManager.h"
#import "LWChannelManager.h"
#import "LWCatalogViewController.h"

/// Owns the root navigation stack for the connected iPhone scene.
@interface LWSceneDelegate : UIResponder <UIWindowSceneDelegate>

/// The scene retains its window through this delegate. It is `nil` until connection.
@property (nonatomic, strong, nullable) UIWindow *window;
@property (nonatomic) BOOL foreground;
@property (nonatomic) BOOL preparingSession;

@end

@implementation LWSceneDelegate

/**
 Installs the root view and presents the window whenever UIKit connects a window scene.

 @param scene The connecting scene. Only a `UIWindowScene` can host this interface.
 @param session The new or restored session that owns the scene.
 @param connectionOptions The launch context. All connections open the same root view.
 */
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:UIWindowScene.class]) {
        return;
    }

    /// A preview has its own catalog and retry handler, independent of the scene's session.
    LWCatalogViewController *root = nil;
#if DEBUG && TARGET_OS_SIMULATOR
    root = [LWCatalogViewController previewIfRequested];
#endif
    if (!root) {
        /// The scene owns the window and must not be retained by the root's retry action.
        __weak typeof(self) weakSelf = self;
        root = [[LWCatalogViewController alloc] initWithCatalog:LWChannelManager.sharedManager
                                                  userManager:LWUserManager.sharedManager
                                                      refresh:^{ [weakSelf loadCatalog]; }];
    }

    /// UIKit manages the title size and placement across orientations.
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:root];
    navigation.navigationBar.prefersLargeTitles = YES;
    navigation.navigationBar.tintColor = UIColor.labelColor;

    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = navigation;
    [self.window makeKeyAndVisible];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sessionRecovered:)
                                              name:LWUserSessionRecoveredNotification object:nil];
}

// The app supports one scene. Parse keeps the current user across scene disconnections.
- (void)sceneWillEnterForeground:(UIScene *)scene {
    self.foreground = YES;
    static dispatch_once_t onceToken;
    static BOOL configured;
    dispatch_once(&onceToken, ^{
        configured = [LWUserManager.sharedManager configureBackend];
    });
    if (!configured || self.preparingSession || LWUserManager.sharedManager.isRecoveringSession) return;
    if (LWUserManager.sharedManager.sessionRecoveryError) {
        [LWUserManager.sharedManager retrySessionRecovery];
        return;
    }

    self.preparingSession = YES;
    [LWUserManager.sharedManager prepareSessionWithCompletion:^(NSError *error) {
        self.preparingSession = NO;
        if (!self.foreground) return;
        if (error && [LWUserManager.sharedManager recoverFromInvalidSessionError:error]) return;
        // A saved guest can load the public list after a subscription refresh fails. An unsaved
        // guest must wait for `sessionRecovered:` so retry saves that same guest first.
        if (LWUserManager.sharedManager.sessionRecoveryError) return;
        [self loadCatalog];
    }];
}

- (void)sessionRecovered:(NSNotification *)note {
    if (self.foreground) [self loadCatalog];
}

- (void)loadCatalog {
    [LWChannelManager.sharedManager startListening];
    [LWChannelManager.sharedManager refreshWithCompletion:nil];
}

- (void)sceneDidEnterBackground:(UIScene *)scene {
    self.foreground = NO;
    [LWChannelManager.sharedManager stopListening];
}

- (void)sceneDidDisconnect:(UIScene *)scene {
    [self sceneDidEnterBackground:scene];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

@end
