#import <UIKit/UIKit.h>
#import "LWApplicationSession.h"
#import "LWNotificationResponder.h"
#import "Macros.h"
#import "Playable-Swift.h"

/// UIKit uses the scene configuration in `Info.plist` to create the iPhone window.
@interface LWAppDelegate : UIResponder <UIApplicationDelegate>
@end

@implementation LWAppDelegate

/**
 Installs the notification delegate, which the system requires before launch finishes, and accepts taps on the
 preshow card, for which the system launches the app without a window.
 @param application The starting app.
 @param launchOptions Unused, because each scene receives its own launch context.
 @returns Always `YES`.
 */
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary<UIApplicationLaunchOptionsKey, id> *)launchOptions {
    UNUserNotificationCenter.currentNotificationCenter.delegate = LWNotificationResponder.sharedResponder;
    [LWPreshowActivityCenter prepareListening:^{ (void)LWApplicationSession.sharedSession; }];
    return YES;
}

/**
 Passes on the token that only a configured session requests.
 @param application The running app.
 @param deviceToken Current token of this device.
 */
- (void)application:(UIApplication *)application didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)deviceToken {
    [LWApplicationSession.sharedSession receiveDeviceToken:deviceToken];
}

/**
 Passes on a silent push, for which the system wakes or launches the app in the background.
 @param application The running app.
 @param userInfo Payload of the push.
 @param completionHandler Must be called within 30 seconds.
 */
- (void)application:(UIApplication *)application didReceiveRemoteNotification:(NSDictionary *)userInfo
    fetchCompletionHandler:(void (^)(UIBackgroundFetchResult))completionHandler {
    [LWApplicationSession.sharedSession receiveSilentPush:userInfo completion:completionHandler];
}

/**
 Records a failed registration. The next return to the foreground tries again.
 @param application The running app.
 @param error Reason, such as a missing push entitlement.
 */
- (void)application:(UIApplication *)application didFailToRegisterForRemoteNotificationsWithError:(NSError *)error {
    LWLogError(@"could not register for remote notifications: %@", error.localizedDescription);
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
