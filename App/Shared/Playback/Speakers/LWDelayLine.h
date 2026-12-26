//
//  LWDelayLine.h
//  Holds sound back by a time that may change while it plays.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import Foundation;

NS_ASSUME_NONNULL_BEGIN

/**
 A ring of the last samples, read at a distance.

 A small change of the distance glides, so the pitch moves by less than anybody hears. A large one crossfades from the
 old place to the new one. Neither clicks.
 */
@interface LWDelayLine : NSObject

/// The most it holds back, in seconds. A group of speakers has no more than its lead of 2 seconds and 4 seconds of buffer.
@property (class, nonatomic, readonly) NSTimeInterval longestDelay;

/// How much later the samples come out, in seconds. Set it from any thread. The sound follows by itself.
@property (atomic) NSTimeInterval delay;

/// Makes room for a format and forgets all samples. Never while `-process:frames:` runs.
/// @param rate     Samples per second.
/// @param channels How many channels each call brings.
- (void)prepareForRate:(double)rate channels:(NSUInteger)channels;

/// Replaces the samples by those of a moment ago. It neither waits nor allocates.
/// @param samples The samples of each channel.
/// @param frames  How many each channel has.
- (void)process:(float *const _Nonnull *_Nonnull)samples frames:(NSUInteger)frames;

@end

NS_ASSUME_NONNULL_END
