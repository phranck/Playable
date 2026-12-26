//
//  LWDelayUnit.h
//  A delay line as a part of an audio engine.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import AVFoundation;

@class LWDelayLine;

NS_ASSUME_NONNULL_BEGIN

/// `AVAudioUnitDelay` holds back 2 seconds at the most, which speakers exceed.
@interface LWDelayUnit : AUAudioUnit

/// @param line Holds the sound back. No other unit may use it.
/// @return A node for an engine.
+ (AVAudioUnit *)nodeWithLine:(LWDelayLine *)line;

@end

NS_ASSUME_NONNULL_END
