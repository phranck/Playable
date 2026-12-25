//
//  LWEpisodeTap.h
//  Reads along what AVPlayer plays and holds it back for speakers.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import AVFoundation;

NS_ASSUME_NONNULL_BEGIN

/// Sits between the decoder and the output of one player item.
@interface LWEpisodeTap : NSObject

/// @param longestDelay The most `delay` can be, in seconds. 0 saves the memory for it.
/// @return The tap.
- (instancetype)initWithLongestDelay:(NSTimeInterval)longestDelay NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Puts the tap into the sound of an item. Only once.
- (void)attachToItem:(AVPlayerItem *)item track:(AVAssetTrack *)track;

/// Whether anybody wants the samples. Without it none are copied.
@property (atomic) BOOL isWatched;

/// How much later than `handler` receives them the samples are played, in seconds.
@property (atomic) NSTimeInterval delay;

/// Receives the samples on `queue` together with the seconds until they are heard without `delay`.
@property (atomic, copy, nullable) void (^handler)(AVAudioPCMBuffer *buffer, NSTimeInterval ahead);

/// Where `handler` is called.
@property (nonatomic, readonly) dispatch_queue_t queue;

@end

NS_ASSUME_NONNULL_END
