#import <UserNotifications/UserNotifications.h>
#import "LWAudioSettingsPreferences.h"
#import "LWChannel.h"

NS_ASSUME_NONNULL_BEGIN
@class LWChannelManager, LWLiveAnnouncementPolicy, LWPodcastFavorites, LWUserManager;

/// Everything the app asks permission for: texts, sounds and the number on its icon.
FOUNDATION_EXPORT const UNAuthorizationOptions LWNotificationOptions;

/// The two calls the announcer makes on the notification center, so that tests never reach the system.
@protocol LWNotificationRequesting <NSObject>
/**
 Asks for permission. The system shows its question only while the listener has not decided.
 @param options Kinds of notification to allow.
 @param completionHandler Receives the decision on any thread.
 */
- (void)requestAuthorizationWithOptions:(UNAuthorizationOptions)options
                      completionHandler:(void (^)(BOOL granted, NSError *_Nullable error))completionHandler;
/**
 Delivers a notification. Without permission the system rejects it.
 @param request Content under an identifier. A repeated identifier replaces the earlier notification.
 @param completionHandler Receives a rejection on any thread, or `nil` to ignore it.
 */
- (void)addNotificationRequest:(UNNotificationRequest *)request
         withCompletionHandler:(nullable void (^)(NSError *_Nullable error))completionHandler;
@end

/// The system's center already implements both calls.
@interface UNUserNotificationCenter (LWNotificationRequesting) <LWNotificationRequesting>
@end

/**
 Announces broadcasts the catalog reports while the app runs, and asks for permission when the listener
 adds a favorite. Main thread only.

 The first catalog after launch or a return from the background is only a starting point. Nothing in it
 and no earlier report is announced.
 */
@interface LWLocalAnnouncer : NSObject
/**
 Starts observing without asking for permission.
 @param catalog Source of the state reports and podcast titles.
 @param users Owner of the listener. Without one the subscriptions are unknown.
 @param favorites Selection shared by every display. Its `didAddFavorite` belongs to this object from now on.
 @param policy Decides what is announced, fresh and without broadcasts.
 @param center Receives the permission request and the announcements.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)users
                      favorites:(LWPodcastFavorites *)favorites policy:(LWLiveAnnouncementPolicy *)policy
                         center:(id<LWNotificationRequesting>)center;
- (instancetype)init NS_UNAVAILABLE;
/**
 Delivers an announcement in place of the default, which adds a notification with the texts of the policy.
 It receives the podcast as the catalog shows it, the registration that went on air, its state and the decision.
 */
@property (nonatomic, copy, nullable) void (^deliver)(LWChannel *podcast, NSString *identifier, LWChannelState state, LWAudioAnnouncement mode);
/// Called on the main thread after the listener has answered the question for permission.
@property (nonatomic, copy, nullable) dispatch_block_t didAnswerPermission;
/**
 Decides how a push that arrived in the open app is shown, so that no phase of a broadcast is announced twice.
 @param state Name of the new state as the backend sends it.
 @param identifier Registration that went on air.
 @returns `LWAudioAnnouncementNone` if this phase was already announced or running.
 */
- (LWAudioAnnouncement)announcementForPushedState:(NSString *)state identifier:(NSString *)identifier;
/**
 Announces a followed podcast whose broadcast this device reported to iCloud, because the push goes only to others.
 Unlike the catalog's reports, this also happens while the app is hidden.
 @param identifier Registration that went on air.
 @param state Preshow or live.
 */
- (void)announceOwnReport:(NSString *)identifier state:(LWChannelState)state;
/// Takes the next loaded catalog as a new starting point. Call it when the app becomes visible.
- (void)awaitCatalog;
/// Announces nothing until `awaitCatalog`. Call it when the app is hidden, because playback keeps the catalog connected.
- (void)suspend;
@end
NS_ASSUME_NONNULL_END
