#import <UserNotifications/UserNotifications.h>
#import "LWAudioSettingsPreferences.h"
#import "LWChannel.h"

NS_ASSUME_NONNULL_BEGIN

/// Where a state change was reported.
typedef NS_ENUM(NSInteger, LWAnnouncementSource) {
    /// LiveQuery or a silent push. It reports every podcast and displays nothing by itself.
    LWAnnouncementSourceLocal,
    /// An alert push. The backend sends it to followers only.
    LWAnnouncementSourcePush
};

/// Receives an announcement that had to wait for the subscriptions.
typedef void (^LWAnnouncementHandler)(NSString *identifier, LWChannelState state, LWAudioAnnouncement mode);

/**
 Decides which broadcasts are announced, without contacting the notification system.

 A broadcast allows one announcement for its preshow and one for going live, whichever source reports
 it first. It ends when the podcast is offline or merely online. Breaks and tests belong to it. Main
 thread only.
 */
@interface LWLiveAnnouncementPolicy : NSObject
/**
 Starts with no broadcasts and unknown subscriptions.
 @param preferences Saved modes, read again for every decision.
 */
- (instancetype)initWithPreferences:(LWAudioSettingsPreferences *)preferences;
- (instancetype)init NS_UNAVAILABLE;
/**
 Takes one report of a state.
 @param state New state named by the report, which can be ahead of the catalog.
 @param identifier Podcast concerned.
 @param source Origin of the report.
 @returns How to announce it now. `LWAudioAnnouncementNone` also covers a followed podcast reported
 locally, which is left to its push, and a report held until the subscriptions are known.
 */
- (LWAudioAnnouncement)announcementForState:(LWChannelState)state identifier:(NSString *)identifier source:(LWAnnouncementSource)source;
/// Drops every known phase before a new starting point. Some broadcasts may have ended unnoticed.
- (void)forgetBroadcasts;

/**
 Takes a state that nobody reported as it happened, at launch or after a time in the background. Phases
 already reached stay silent.
 @param state State in the loaded catalog. A preshow still allows the announcement for going live.
 @param identifier Podcast concerned.
 */
- (void)adoptState:(LWChannelState)state identifier:(NSString *)identifier;
/**
 Adopts the listener's subscriptions and settles the reports held for them.
 @param identifiers Followed podcasts, or `nil` while they are unknown, such as after signing out.
 @param handler Called before this method returns, once for each held report that is still due.
 */
- (void)setFollowedIdentifiers:(nullable NSSet<NSString *> *)identifiers handler:(LWAnnouncementHandler)handler;
/**
 Builds a notification that `LWLinkRouter` can open again.
 @param channel Podcast to name.
 @param state Preshow or live.
 @param mode Decision for this announcement. Sound means the system's default sound.
 @returns Content without a trigger or request.
 */
+ (UNNotificationContent *)contentForChannel:(LWChannel *)channel state:(LWChannelState)state mode:(LWAudioAnnouncement)mode;
@end
NS_ASSUME_NONNULL_END
