//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWNotificationCoordinator.h"

NSString *const kRemoteNotificationApsKey           = @"aps";
NSString *const kRemoteNotificationAlertKey         = @"alert";
NSString *const kRemoteNotificationSoundKey        = @"sound";
NSString *const kRemoteNotificationPayloadKey       = @"payload";
NSString *const kRemoteNotificationCategoryKey      = @"category";

static NSString *const kPushNotificationChannelCreatedKey              = @"CHANNEL_CREATED";
static NSString *const kPushNotificationChannelRemovedKey              = @"CHANNEL_REMOVED";
static NSString *const kPushNotificationChannelStateUpdatedKey         = @"CHANNEL_STATE_UPDATED";
static NSString *const kPushNotificationChannelListenerCountUpdatedKey = @"CHANNEL_LISTENER_COUNT_UPDATED";
static NSString *const kPushNotificationUserUpdatedKey                 = @"USER_UPDATED";
static NSString *const kPushNotificationUserChannelsUpdatedKey         = @"USER_CHANNELS_UPDATED";

@interface LWNotificationCoordinator ()
@property (nonatomic, copy) NSDictionary<NSString *, id> *remoteNotification;
@end

@implementation LWNotificationCoordinator

+ (instancetype)coordinatorWithRemoteNotification:(NSDictionary<NSString *, id> *)remoteNotification {
    return [[[self class] alloc] initWithRemoteNotification:remoteNotification];
}

- (instancetype)initWithRemoteNotification:(NSDictionary<NSString *, id> *)remoteNotification {
    self = [super init];
    if (!self) return nil;

    self.remoteNotification = remoteNotification;

    return self;
}

- (void)dealloc {
    LWLogInfo(@"dealloc");
}

// MARK: - Process Push Notification Categories

- (void)handleRemoteNotification {
    NSDictionary<NSString *, id> *aps = self.remoteNotification[kRemoteNotificationApsKey];
    NSDictionary<NSString *, id> *payload = self.remoteNotification[kRemoteNotificationPayloadKey];

    LWLogInfo(@"aps: %@", aps);
    LWLogInfo(@"payload: %@", payload);

    let category = (NSString *)aps[kRemoteNotificationCategoryKey];

    if ([category isEqualToString:kPushNotificationChannelCreatedKey]) {
        [self handlePushNotificationChannelCreated:payload];
    }
    else if ([category isEqualToString:kPushNotificationChannelRemovedKey]) {
        [self handlePushNotificationChannelRemoved:payload];
    }
    else if ([category isEqualToString:kPushNotificationChannelStateUpdatedKey]) {
        [self handlePushNotificationChannelStateUpdated:payload];
    }
    else if ([category isEqualToString:kPushNotificationChannelListenerCountUpdatedKey]) {
        [self handlePushNotificationChannelListenerCountUpdated:payload];
    }
    else if ([category isEqualToString:kPushNotificationUserUpdatedKey] || [category isEqualToString:kPushNotificationUserChannelsUpdatedKey]) {
        [self handlePushNotificationUserUpdated:payload];
    }
}

// MARK: - Handle Push Notifications

- (void)handlePushNotificationChannelCreated:(NSDictionary<NSString *, id> *)payload {
}

- (void)handlePushNotificationChannelRemoved:(NSDictionary<NSString *, id> *)payload {
}

- (void)handlePushNotificationChannelStateUpdated:(NSDictionary<NSString *, id> *)payload {
    let nc = NSNotificationCenter.defaultCenter;
    [nc postNotificationName:LWPushNotificationChannelStateUpdated object:nil userInfo:payload];
}

- (void)handlePushNotificationChannelListenerCountUpdated:(NSDictionary<NSString *, id> *)payload {
    let nc = NSNotificationCenter.defaultCenter;
    [nc postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil userInfo:payload];
}

- (void)handlePushNotificationUserUpdated:(NSDictionary<NSString *, id> *)payload {
    [LWUserManager.sharedManager updateUserWithCompletion:^{
        let nc = NSNotificationCenter.defaultCenter;
        [nc postNotificationName:LWChannelSubscriptionUpdatedNotification object:payload];
    }];
}

@end
