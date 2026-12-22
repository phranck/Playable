//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "PFUser+Podlive.h"
#import "LWChannel.h"
#import "LWCatalogNotifications.h"
#import "Macros.h"

@implementation PFUser (Podlive)

- (NSArray<NSString *> *)channelIds {
    return self[kChannelsKeyPath];
}

- (BOOL)hasSubscribedChannels {
    return self.channelIds.count > 0;
}

- (BOOL)isSubscribedToChannel:(LWChannel *)channel {
    return [self.channelIds containsObject:channel.channelId];
}

- (void)toggleSubscriptionForChannel:(LWChannel *)channel{
    if ([self isSubscribedToChannel:channel]) {
        LWLogInfo(@"turn off subscription");
        [self removeObject:channel.channelId forKey:kChannelsKeyPath];
    }
    else {
        LWLogInfo(@"turn on subscription");
        [self addUniqueObject:channel.channelId forKey:kChannelsKeyPath];
    }
    // The interface shows the subscription the moment it is toggled, so the save has to keep that
    // promise on a connection that is slow or gone. This one is written to disk and sent when the
    // network allows, including after the app has been quit and opened again, whereas a background
    // save simply fails and leaves the screen saying something the server never heard.
    [self saveEventually];
    [NSNotificationCenter.defaultCenter postNotificationName:LWChannelSubscriptionUpdatedNotification object:channel];
}

@end
