//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@interface LWNotificationCoordinator : NSObject

+ (instancetype)coordinatorWithRemoteNotification:(NSDictionary<NSString *, id> *)remoteNotification;
- (instancetype)init NS_UNAVAILABLE;

- (void)handleRemoteNotification;

@end

FOUNDATION_EXPORT NSString *const kRemoteNotificationApsKey;
FOUNDATION_EXPORT NSString *const kRemoteNotificationAlertKey;
FOUNDATION_EXPORT NSString *const kRemoteNotificationSoundKey;
FOUNDATION_EXPORT NSString *const kRemoteNotificationPayloadKey;
FOUNDATION_EXPORT NSString *const kRemoteNotificationCategoryKey;
