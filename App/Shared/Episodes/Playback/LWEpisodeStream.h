//
//  LWEpisodeStream.h
//  Plays one episode and hands out what it plays.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAudioStream.h"

@class LWWebLoader;

NS_ASSUME_NONNULL_BEGIN

/**
 Plays a file that has a beginning and an end, so it can be paused and left at any moment.

 Spectrum, speakers, volume and delay work as with a broadcast. Used on the main thread.
 */
@interface LWEpisodeStream : LWAudioStream

/**
 @param url      Where the file is. It comes from a feed and is loaded by the rules of `LWWebLoader`.
 @param position Where to begin, in seconds.
 @param loader   How it is loaded, normally `sharedLoader`.
 @return The stream. Nothing is loaded before `-play`.
 */
- (instancetype)initWithURL:(NSURL *)url position:(NSTimeInterval)position loader:(LWWebLoader *)loader NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithURL:(NSURL *)url NS_UNAVAILABLE;

/// Loads all audio of the app.
@property (class, nonatomic, readonly) LWWebLoader *sharedLoader;

/// How much later the listener hears what is handed out, in seconds. Speakers play about two seconds behind.
@property (nonatomic) NSTimeInterval latency;

/// What is heard, or where it will go on, in seconds. While it jumps, this is already the target.
@property (nonatomic, readonly) NSTimeInterval position;

/// The measured length in seconds, or 0 until it is known. A file that only allows a guess tells it at its end.
@property (nonatomic, readonly) NSTimeInterval length;

/// What the size of the file and its first bit rate lead to in seconds, where nothing better is known. Otherwise 0.
@property (nonatomic, readonly) NSTimeInterval guessedLength;

/// Called on the main thread once the last sound has played. A connection that broke off fails instead.
@property (nonatomic, copy, nullable) dispatch_block_t finishedHandler;

/// Holds the sound and keeps what has been loaded. `-play` goes on.
- (void)pause;

/// Goes on elsewhere, or waits there while it is paused.
/// @param position The target in seconds.
- (void)jumpTo:(NSTimeInterval)position;

@end

NS_ASSUME_NONNULL_END
