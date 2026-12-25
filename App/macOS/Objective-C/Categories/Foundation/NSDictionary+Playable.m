//
//  Created by Frank Gregor on 21/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "NSDictionary+Playable.h"
#import "LWChannel.h"

@implementation NSDictionary (Playable)

- (NSIndexPath *)indexPathForChannelWithId:(NSString *)channelId {
    __block NSIndexPath *_indexPath = nil;

    [self enumerateKeysAndObjectsUsingBlock:^(NSNumber *sectionNumber, NSOrderedSet<LWChannel *> *sectionChannels, BOOL *stop) {
        [sectionChannels enumerateObjectsUsingBlock:^(LWChannel *theChannel, NSUInteger idx, BOOL *stop) {
            if ([theChannel memberWithId:channelId]) {
                _indexPath = [NSIndexPath indexPathForItem:idx inSection:sectionNumber.integerValue];
                *stop = YES;
            }
        }];
    }];

    return _indexPath;
}

@end
