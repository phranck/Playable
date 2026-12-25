//
//  LWAudioStream_Private.h
//  What a stream with another source than a broadcast builds on.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAudioStream.h"

NS_ASSUME_NONNULL_BEGIN

@interface LWAudioStream (Subclassing)

/// Reports a status once, on the main thread.
- (void)setStatus:(LWAudioStreamStatus)status error:(nullable NSError *)error;

/// Ends everything that runs. Also called while the stream is released.
- (void)teardown;

/// Has to come before `-analyse:`, and again whenever the rate changes.
- (void)prepareSpectrumForSampleRate:(double)sampleRate;

/// Measures samples for `spectrumHandler`. Always called on the same queue.
- (void)analyse:(AVAudioPCMBuffer *)buffer;

@end

NS_ASSUME_NONNULL_END
