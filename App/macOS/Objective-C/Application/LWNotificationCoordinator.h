//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWCatalogNotifications.h"

@interface LWNotificationCoordinator : NSObject

+ (instancetype)coordinatorWithRemoteNotification:(NSDictionary<NSString *, id> *)remoteNotification;
- (instancetype)init NS_UNAVAILABLE;

- (void)handleRemoteNotification;

@end

