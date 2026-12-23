#import <TargetConditionals.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#else
#import <AppKit/AppKit.h>
#endif
#import <UserNotifications/UserNotifications.h>

NS_ASSUME_NONNULL_BEGIN

/// The two calls made on the application, so that tests never reach Apple's push service.
@protocol LWRemoteNotificationRegistering <NSObject>
/// Allows the delivery of pushes to this device. iCloud finds it by itself.
- (void)registerForRemoteNotifications;
/// Ends the delivery of pushes to this device.
- (void)unregisterForRemoteNotifications;
@end

/// The application already implements both calls.
#if TARGET_OS_IOS
@interface UIApplication (LWRemoteNotificationRegistering) <LWRemoteNotificationRegistering>
@end
#else
@interface NSApplication (LWRemoteNotificationRegistering) <LWRemoteNotificationRegistering>
@end
#endif

/**
 Asks for the current permission without showing a question.
 @param completion Receives the status and the setting for the number on the app icon on any thread.
 */
typedef void (^LWPushAuthorization)(void (^completion)(UNAuthorizationStatus status, UNNotificationSetting badge));

/**
 Checks what the listener allows on this device, and registers it for pushes or ends that. Whether it needs any also
 depends on the followed podcasts, so `LWBroadcastSubscriptions` decides after each check. It never shows a question.
 Main thread only.
 */
@interface LWPushRegistration : NSObject
/**
 Observes the saved mode. The first check waits for `update`.
 @param defaults Store of the mode for followed podcasts.
 @param application Receives the registrations.
 @param authorization Reads the current permission.
 */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults
                     application:(id<LWRemoteNotificationRegistering>)application
                   authorization:(LWPushAuthorization)authorization;
- (instancetype)init NS_UNAVAILABLE;
/// Called on the main thread after every check with whether the listener allows and wants announcements of followed
/// podcasts, and whether the app icon may show a number.
@property (nonatomic, copy, nullable) void (^didCheck)(BOOL wanted, BOOL counting);
/// Adds the number on the app icon to a permission from an earlier version, which did not ask for it. Called at most
/// once per launch and only after the listener has allowed notifications, when the system shows no question anymore.
@property (nonatomic, copy, nullable) void (^extendPermission)(dispatch_block_t completion);
/**
 Checks the current permission and mode. Call it at launch, on every return to the
 foreground and after the listener has answered the system's question.
 */
- (void)update;
/**
 Allows or ends the delivery of pushes to this device only. The subscriptions in iCloud stay as they are.
 @param needed Whether this device has a use for any push. `YES` registers again each time, which repeats a failed attempt.
 */
- (void)registerIfNeeded:(BOOL)needed;
@end
NS_ASSUME_NONNULL_END
