//
//  LWEpisode.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisode.h"

@implementation LWEpisodeLink

- (instancetype)initWithTitle:(NSString *)title address:(NSURL *)address {
    if (!(self = [super init])) return nil;
    _title = [title copy];
    _address = [address copy];
    return self;
}

@end

@implementation LWEpisodeChapter

- (instancetype)initWithStart:(NSTimeInterval)start title:(NSString *)title address:(NSURL *)address {
    if (!(self = [super init])) return nil;
    _start = start;
    _title = [title copy];
    _address = [address copy];
    return self;
}

@end

@implementation LWEpisode

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _podcastID = _guid = _title = @"";
    _persons = @[];
    _listed = YES;
    return self;
}

@end
