//
//  LWEpisodeTap.h
//  Reads along what AVPlayer plays and holds it back for speakers.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import AVFoundation;

@class LWDelayLine;

NS_ASSUME_NONNULL_BEGIN

/// Sits between the decoder and the output of one player item.
@interface LWEpisodeTap : NSObject

/// @param line Holds back what is played, but not what `handler` receives. `nil` plays at once.
/// @return The tap.
- (instancetype)initWithDelayLine:(nullable LWDelayLine *)line NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Puts the tap into the sound of an item. Only once.
- (void)attachToItem:(AVPlayerItem *)item track:(AVAssetTrack *)track;

/// Whether anybody wants the samples. Without it none are copied.
@property (atomic) BOOL isWatched;

/// Receives the samples on `queue`, and when they are heard without the line, in seconds of the host clock.
/// Before the player runs that is only expected, and `isCertain` is `NO`.
@property (atomic, copy, nullable) void (^handler)(AVAudioPCMBuffer *buffer, NSTimeInterval heard, BOOL isCertain);

/// Where `handler` is called.
@property (nonatomic, readonly) dispatch_queue_t queue;

@end

NS_ASSUME_NONNULL_END
