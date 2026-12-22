#import <UIKit/UIKit.h>
#import "LWNotificationResponder.h"

/// UIKit uses the scene configuration in `Info.plist` to create the iPhone window.
@interface LWAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation LWAppDelegate

/**
 Installs the notification delegate, which the system requires before launch finishes.
 @param application The starting app.
 @param launchOptions Unused, because each scene receives its own launch context.
 @returns Always `YES`.
 */
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary<UIApplicationLaunchOptionsKey, id> *)launchOptions {
    UNUserNotificationCenter.currentNotificationCenter.delegate = LWNotificationResponder.sharedResponder;
    return YES;
}
@end

/**
 Starts the UIKit event loop with the iPhone application delegate.

 @param argc The number of arguments supplied by the system, including the executable name.
 @param argv The corresponding argument vector, passed unchanged to UIKit.
 @returns The exit status from `UIApplicationMain` if it returns.
 */
int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(LWAppDelegate.class));
    }
}
