#import <UIKit/UIKit.h>

/// Owns the root navigation stack for the connected iPhone scene.
@interface LWSceneDelegate : UIResponder <UIWindowSceneDelegate>

/// The scene retains its window through this delegate. It is `nil` until connection.
@property (nonatomic, strong, nullable) UIWindow *window;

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

    /// The root title follows the product name in the iPhone bundle.
    UIViewController *root = UIViewController.new;
    root.title = [NSBundle.mainBundle objectForInfoDictionaryKey:(__bridge NSString *)kCFBundleNameKey];
    root.view.backgroundColor = UIColor.systemBackgroundColor;

    /// UIKit manages the title size and placement across orientations.
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:root];
    navigation.navigationBar.prefersLargeTitles = YES;

    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = navigation;
    [self.window makeKeyAndVisible];
}

@end
