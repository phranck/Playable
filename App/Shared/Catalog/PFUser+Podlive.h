//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import ParseCore;

@class LWChannel;

@interface PFUser (Podlive)

@property (nullable, nonatomic, readonly) NSArray<NSString *> *channelIds;

@property (nonatomic, readonly) BOOL hasSubscribedChannels;

- (BOOL)isSubscribedToChannel:(LWChannel *_Nonnull)channel;
- (void)toggleSubscriptionForChannel:(LWChannel *_Nonnull)channel;

@end
