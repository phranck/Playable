#import <UserNotifications/UserNotifications.h>

NS_ASSUME_NONNULL_BEGIN
@class LWLinkRouter, LWLocalAnnouncer;

/**
 Shows notifications while the app is open and opens the selected ones, on the main thread.

 It exists before any window or backend session, because the system expects its delegate before launch
 finishes. A selection made without a window waits for the next one.
 */
@interface LWNotificationResponder : NSObject <UNUserNotificationCenterDelegate>
/// The notification center keeps no strong reference to its delegate, so this one lasts as long as the app.
+ (instancetype)sharedResponder;
/// Route of the phone window used last. Setting it opens a selection that was waiting for a window.
@property (nonatomic, weak, nullable) LWLinkRouter *links;
/// Decides about broadcast pushes in the open app. Without it, they are shown like any other notification.
@property (nonatomic, weak, nullable) LWLocalAnnouncer *announcer;
/**
 Opens a selected notification once, however many callbacks deliver it.
 @param response Response from the notification center or from a connecting scene. Dismissals open nothing.
 */
- (void)openResponse:(UNNotificationResponse *)response;
@end
NS_ASSUME_NONNULL_END
