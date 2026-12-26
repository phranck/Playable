//
//  LWSpeakerDelay.h
//  How much later AirPlay speakers play than this Mac would.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import Foundation;

NS_ASSUME_NONNULL_BEGIN

/**
 Makes one steady delay out of many readings.

 It follows a change that lasts and ignores what only fluctuates. Used by one thread at a time.
 */
@interface LWSpeakerDelay : NSObject

/// The delay in seconds. Before the first reading it is what a new group of speakers normally needs.
@property (nonatomic, readonly) NSTimeInterval seconds;

/**
 Takes what was measured for some samples.

 The first reading counts at once. After it only the middle of half a second of readings does, and only where it is
 further away than anybody could hear.

 @param reading  How much later the speakers play these samples, in seconds. NAN where they cannot tell.
 @param duration How long the samples last, in seconds.
 @return Whether `seconds` changed.
 */
- (BOOL)noteReading:(NSTimeInterval)reading lasting:(NSTimeInterval)duration;

@end

NS_ASSUME_NONNULL_END
