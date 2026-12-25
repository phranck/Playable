//
//  LWShelfPodcast.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPodcast.h"

BOOL LWShelfBroadcastIsAudible(LWShelfBroadcast broadcast) {
    return broadcast == LWShelfBroadcastLive || broadcast == LWShelfBroadcastEnding;
}

@implementation LWShelfPodcast

- (instancetype)initWithIdentifier:(NSString *)identifier name:(NSString *)name {
    if (!(self = [super init])) return nil;

    _identifier = [identifier copy];
    _bookID = _identifier;
    _name = [name copy];
    _text = @"";
    _creator = @"";

    return self;
}

@end
