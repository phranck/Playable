#import "LWCatalogNotifications.h"
#import "Macros.h"

NSSTRING_CONSTANT(LWCatalogDidFinishLoadingNotification);
NSSTRING_CONSTANT(LWCatalogDidRegroupNotification);
NSSTRING_CONSTANT(LWUserUpdatedNotification);
NSSTRING_CONSTANT(LWPushNotificationChannelStateUpdated);
NSSTRING_CONSTANT(LWChannelSubscriptionUpdatedNotification);
NSSTRING_CONSTANT(LWChannelSubscriptionRefusedNotification);
NSSTRING_CONSTANT(LWChannelFollowerCountUpdatedNotification);
NSSTRING_CONSTANT(LWPushNotificationChannelListenerCountUpdated);
NSSTRING_CONSTANT(LWLogInSuccessNotification);
NSSTRING_CONSTANT(LWLogInFailureNotification);
NSSTRING_CONSTANT(LWSignUpSuccessNotification);
NSSTRING_CONSTANT(LWSignUpFailureNotification);
NSSTRING_CONSTANT(LWLogOutNotification);
NSSTRING_CONSTANT(LWUserSessionRecoveredNotification);
NSSTRING_CONSTANT(LWUserSessionRecoveryFailedNotification);

NSString *const LWParseRealtimeNotifications = @"realtimeNotifications";

NSString *const kChannelsKeyPath = @"channels";
NSString *const kUserKeyPath = @"user";
NSString *const kRemoteNotificationPayloadKey = @"payload";
NSString *const kUserInfoChannelIdKey = @"channelId";
NSString *const kUserInfoChannelStateKey = @"newState";
NSString *const kUserInfoChangeDateKey = @"changedAt";
NSString *const kUserInfoBroadcastEndedKey = @"broadcastEnded";
NSString *const kUserInfoListenerCountKey = @"listenerCount";
NSString *const kUserInfoFollowerCountKey = @"followerCount";
