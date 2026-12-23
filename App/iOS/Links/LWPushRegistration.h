#import <UIKit/UIKit.h>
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
@interface UIApplication (LWRemoteNotificationRegistering) <LWRemoteNotificationRegistering>
@end

/**
 Asks for the current permission without showing a question.
 @param completion Receives the status and the setting for the number on the app icon on any thread.
 */
typedef void (^LWPushAuthorization)(void (^completion)(UNAuthorizationStatus status, UNNotificationSetting badge));

/**
 Keeps this device registered for pushes exactly while the listener allows notifications and wants them for
 followed podcasts, which also covers the pushes for the number on the app icon. It never shows a question. Main thread only.
 */
@interface LWPushRegistration : NSObject
/**
 Observes the saved mode. The first registration waits for `update`.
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
 Registers or unregisters according to the current permission and mode. Call it at launch, on every return to the
 foreground and after the listener has answered the system's question.
 */
- (void)update;
@end
NS_ASSUME_NONNULL_END
