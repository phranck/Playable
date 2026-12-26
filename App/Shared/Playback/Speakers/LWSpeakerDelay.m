//
//  LWSpeakerDelay.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWDelayLine.h"
#import "LWSpeakerDelay.h"

/// AirplayKit plays the first sample 2 seconds after it has gathered half a second.
static const NSTimeInterval kGuess = 2.5;
/// Two sources closer than about 20 milliseconds are heard as one. This stays far below.
static const NSTimeInterval kTolerance = 0.005;
/// How much sound a change has to last.
static const NSTimeInterval kWindow = 0.5;

@implementation LWSpeakerDelay {
    NSMutableArray<NSNumber *> *_readings;
    NSTimeInterval _gathered;
    BOOL _isMeasured;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _seconds = kGuess;
    _readings = NSMutableArray.new;
    return self;
}

- (BOOL)noteReading:(NSTimeInterval)reading lasting:(NSTimeInterval)duration {
    if (!isfinite(reading)) return NO;
    reading = MIN(MAX(reading, 0), LWDelayLine.longestDelay);
    if (!_isMeasured) {
        _isMeasured = YES;
        _seconds = reading;
        return YES;
    }
    [_readings addObject:@(reading)];
    _gathered += duration;
    if (_gathered < kWindow) return NO;
    [_readings sortUsingSelector:@selector(compare:)];
    NSTimeInterval middle = _readings[_readings.count / 2].doubleValue;
    [_readings removeAllObjects];
    _gathered = 0;
    if (fabs(middle - _seconds) <= kTolerance) return NO;
    _seconds = middle;
    return YES;
}

@end
