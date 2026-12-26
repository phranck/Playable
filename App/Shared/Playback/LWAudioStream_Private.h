//
//  LWAudioStream_Private.h
//  What a stream with another source than a broadcast builds on.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAudioStream.h"

@class LWDelayLine;

NS_ASSUME_NONNULL_BEGIN

@interface LWAudioStream (Subclassing)

/// Reports a status once, on the main thread.
- (void)setStatus:(LWAudioStreamStatus)status error:(nullable NSError *)error;

/// Ends everything that runs. Also called while the stream is released.
- (void)teardown;

/// Holds back what this Mac plays from now on and follows `speakerDelay`. Each playback needs its own, and only the latest follows.
/// @return The line, or `nil` on the iPhone, which never plays along.
- (nullable LWDelayLine *)newDelayLine;

/// Measures `speakerDelay` with samples that are about to be handed out.
/// @param heard    When this Mac would play the first of them without waiting, in seconds of the host clock.
/// @param duration How long they last, in seconds.
- (void)noteSamplesHeardAt:(NSTimeInterval)heard lasting:(NSTimeInterval)duration;

/// Has to come before `-analyse:`, and again whenever the rate changes.
- (void)prepareSpectrumForSampleRate:(double)sampleRate;

/// Measures samples for `spectrumHandler`. Always called on the same queue.
- (void)analyse:(AVAudioPCMBuffer *)buffer;

@end

NS_ASSUME_NONNULL_END
