//
//  LWEpisode.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisode.h"

/// Whoever stops earlier has not started, in seconds.
static const NSTimeInterval kBeginning = 10;
/// What may be missing at the end of an episode that was heard, in seconds and as a part of a short one.
static const NSTimeInterval kEnding = 60;
static const double kEndingOfShort = 0.05;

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
    _podcastID = _guid = _title = _summary = @"";
    _persons = @[];
    _listed = YES;
    return self;
}

- (void)takePosition:(NSTimeInterval)position length:(NSTimeInterval)length {
    BOOL isMeasured = isfinite(length) && length > 0;
    if (isMeasured) self.duration = length;
    if (!isfinite(position)) position = 0;
    BOOL isAtEnd = isMeasured && position >= length - MIN(kEnding, length * kEndingOfShort);
    if (isAtEnd) self.heard = YES;
    self.position = isAtEnd || position < kBeginning ? 0 : position;
}

- (void)takeListeningOf:(LWEpisode *)other {
    self.position = other.position;
    self.heard = other.isHeard;
    if (other.duration > 0) self.duration = other.duration;
}

@end
