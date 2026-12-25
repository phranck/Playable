#import <Foundation/Foundation.h>

/// Posted for each published result. A discarded response for a previous listener has no publication.
/// Read liveChannels and lastError together.
FOUNDATION_EXPORT NSNotificationName const LWCatalogDidFinishLoadingNotification;
/// Posted by the manager after new corrections changed which registrations form one podcast.
FOUNDATION_EXPORT NSNotificationName const LWCatalogDidRegroupNotification;
FOUNDATION_EXPORT NSNotificationName const LWUserUpdatedNotification;
FOUNDATION_EXPORT NSNotificationName const LWPushNotificationChannelStateUpdated;
FOUNDATION_EXPORT NSNotificationName const LWChannelSubscriptionUpdatedNotification;
/// Posted on the main thread after the server refused a subscription, or its end, for good. The change is taken back already.
FOUNDATION_EXPORT NSNotificationName const LWChannelSubscriptionRefusedNotification;
FOUNDATION_EXPORT NSNotificationName const LWChannelFollowerCountUpdatedNotification;
FOUNDATION_EXPORT NSNotificationName const LWPushNotificationChannelListenerCountUpdated;
FOUNDATION_EXPORT NSNotificationName const LWLogInSuccessNotification;
FOUNDATION_EXPORT NSNotificationName const LWLogInFailureNotification;
FOUNDATION_EXPORT NSNotificationName const LWSignUpSuccessNotification;
FOUNDATION_EXPORT NSNotificationName const LWSignUpFailureNotification;
FOUNDATION_EXPORT NSNotificationName const LWLogOutNotification;
/// Posted after a successful retry or session replacement gives the guest a server ID.
FOUNDATION_EXPORT NSNotificationName const LWUserSessionRecoveredNotification;
/// The notification object is the error that prevented the first guest save or session recovery.
FOUNDATION_EXPORT NSNotificationName const LWUserSessionRecoveryFailedNotification;

/// Installations in this push channel receive a silent push for every changed state and listener count.
FOUNDATION_EXPORT NSString *const LWParseRealtimeNotifications;

FOUNDATION_EXPORT NSString *const kChannelsKeyPath;
FOUNDATION_EXPORT NSString *const kUserKeyPath;
/// A remote or local notification nests its channel fields under this key.
FOUNDATION_EXPORT NSString *const kRemoteNotificationPayloadKey;
FOUNDATION_EXPORT NSString *const kUserInfoChannelIdKey;
/// Push and LiveQuery carry the new state before the next fetch updates the channel.
FOUNDATION_EXPORT NSString *const kUserInfoChannelStateKey;
/// Time of a state change exactly as the server sent it. Missing if the app only found the new state while loading.
FOUNDATION_EXPORT NSString *const kUserInfoChangeDateKey;
/// `YES` when the app saw a registration that was on air go off air. Missing for every other change.
FOUNDATION_EXPORT NSString *const kUserInfoBroadcastEndedKey;
FOUNDATION_EXPORT NSString *const kUserInfoListenerCountKey;
FOUNDATION_EXPORT NSString *const kUserInfoFollowerCountKey;
