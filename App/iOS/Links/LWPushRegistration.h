#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>

NS_ASSUME_NONNULL_BEGIN
@class LWUserManager;

/// The two calls made on the application, so that tests never reach Apple's push service.
@protocol LWRemoteNotificationRegistering <NSObject>
/// Requests a device token, which arrives at the application delegate.
- (void)registerForRemoteNotifications;
/// Ends the delivery of pushes to this device.
- (void)unregisterForRemoteNotifications;
@end

/// The application already implements both calls.
@interface UIApplication (LWRemoteNotificationRegistering) <LWRemoteNotificationRegistering>
@end

/**
 Asks for the current permission without showing a question.
 @param completion Receives the status on any thread.
 */
typedef void (^LWPushAuthorization)(void (^completion)(UNAuthorizationStatus status));

/**
 Keeps this device registered for pushes exactly while the listener allows notifications and wants them for
 followed podcasts. It never asks for permission. Main thread only.
 */
@interface LWPushRegistration : NSObject
/**
 Observes the saved mode. The first registration waits for `update`.
 @param users Stores the device token with the installation.
 @param defaults Store of the mode for followed podcasts.
 @param application Receives the registrations.
 @param authorization Reads the current permission.
 */
- (instancetype)initWithUsers:(LWUserManager *)users defaults:(NSUserDefaults *)defaults
                  application:(id<LWRemoteNotificationRegistering>)application
                authorization:(LWPushAuthorization)authorization;
- (instancetype)init NS_UNAVAILABLE;
/// Called on the main thread after every check with whether the listener allows and wants pushes.
@property (nonatomic, copy, nullable) void (^didCheck)(BOOL wanted);
/**
 Registers or unregisters according to the current permission and mode. Call it at launch, on every return to the
 foreground and after the listener has answered the system's question. It also repeats a failed save of the token.
 */
- (void)update;
/**
 Stores a token. One that arrives after the listener has turned notifications off is ignored.
 @param token Token from the application delegate.
 */
- (void)receiveDeviceToken:(NSData *)token;
@end
NS_ASSUME_NONNULL_END
