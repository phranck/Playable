//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import AVFoundation;

NS_ASSUME_NONNULL_BEGIN

/// Errors this class raises itself, as opposed to the ones the connection hands it.
FOUNDATION_EXPORT NSErrorDomain const LWAudioStreamErrorDomain;

typedef NS_ERROR_ENUM(LWAudioStreamErrorDomain, LWAudioStreamError) {
    /// The address named a playlist, and nothing in it parsed as a stream that could be played.
    LWAudioStreamErrorPlaylistNamesNothing = 1
};

typedef NS_ENUM(NSInteger, LWAudioStreamStatus) {
    /// Nothing is being fetched and nothing is playing.
    LWAudioStreamStatusIdle = 0,

    /// The connection is open and packets are being gathered, at first and again after the sound ran dry.
    LWAudioStreamStatusBuffering,

    /// Sound is coming out.
    LWAudioStreamStatusPlaying,

    /// The stream stopped arriving, or never started. The error says which.
    LWAudioStreamStatusFailed
};


/**
 Plays an endless audio stream, and hands out what it is playing.

 The difference from AVPlayer, which is what this replaces, is the second half of that sentence.
 AVPlayer plays this kind of source perfectly well and gives nothing out: a processing tap on its item
 is created without complaint and never called once, measured over sixteen seconds against a channel
 that was broadcasting. Nothing about a live spectrum is possible from there.

 So the stream is taken apart here instead. The bytes arrive over HTTP, `AudioFileStream` reports the
 audio packets in them, an `AVAudioConverter` turns those into the floating point samples the engine
 wants, and an `AVAudioPlayerNode` plays them. A tap on that node is what the spectrum is drawn from.
 */
@interface LWAudioStream : NSObject

/**
 @param url Where the audio comes from. An endless stream is expected; a file would work too.
            An address ending in `.m3u` or `.pls` is read as a playlist and the first stream it names
            is played instead, because that is what the backend stores for every channel.
 */
- (instancetype)initWithURL:(NSURL *)url NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) NSURL *url;
@property (nonatomic, readonly) LWAudioStreamStatus status;

/**
 Validates both catalog URLs and addresses inside a playlist before opening the connection.
 @param url Candidate stream, or nil for missing metadata.
 @returns Whether the address has a host, an allowed scheme and no credentials. iOS requires HTTPS and rejects `.m3u8` paths.
 */
+ (BOOL)acceptsURL:(nullable NSURL *)url;

/**
 Identifies the playlist formats handled by the stream parser.
 @param url Catalog or playlist address.
 @returns Whether the path ends in `.m3u` or `.pls`.
 */
+ (BOOL)namesPlaylist:(NSURL *)url;

/**
 Resolves a playlist without opening an audio connection.
 @param playlist Validated catalog URL.
 @param completion Receives a stream address or an error on the session queue.
 @returns The running request. Its owner can cancel it when the selection changes.
 */
+ (NSURLSessionDataTask *)resolvePlaylist:(NSURL *)playlist
                              completion:(void (^)(NSURL *_Nullable address, NSError *_Nullable error))completion;

/// Between 0 and 1.
@property (nonatomic, assign) float volume;

/// Called on the main thread whenever the status changes. The error is set only for a failure.
@property (nonatomic, copy, nullable) void (^statusHandler)(LWAudioStreamStatus status, NSError *_Nullable error);

/**
 Called on the main thread with the loudness of each band of the spectrum, from low to high.

 Each figure runs from 0 to 1, where 1 is as loud as the band gets. Set it to nil and no analysis is
 done at all, so a player nobody is watching costs nothing.
 */
@property (nonatomic, copy, nullable) void (^spectrumHandler)(NSArray<NSNumber *> *bands);

/**
 Called with the samples as they are played, on the engine's own thread.

 The buffers are what comes out of the player node, in whatever format the stream turned out to be,
 so whoever takes them converts. It is the same reading the spectrum is measured from, because a node
 carries one tap per bus and both want the audio exactly as it is heard. Set it to nil and nothing is
 handed out.

 Called from a thread that is producing audio, so what it does must not block or wait.
 */
@property (nonatomic, copy, nullable) void (^audioHandler)(AVAudioPCMBuffer *buffer);

/**
 Whether the local output stays silent.

 Set whilst the audio is going somewhere else, so that it is moved rather than doubled. Everything
 upstream carries on, so -audioHandler and the spectrum are unaffected.
 */
@property (nonatomic, assign, getter=isLocalOutputSilenced) BOOL localOutputSilenced;

/**
 Tells in how many seconds AirPlay speakers play what `audioHandler` receives next. `nil` while there are no speakers.

 It is asked before each call of `audioHandler`, on the same thread, and answers NAN where it cannot tell.
 */
@property (atomic, copy, nullable) NSTimeInterval (^speakerLatency)(void);

/**
 How much later the speakers play than this Mac would without waiting, in seconds.

 Measured whenever samples are handed out. Until then it is what a group normally needs, and 0 without speakers.
 */
@property (nonatomic, readonly) NSTimeInterval speakerDelay;

/// Whether this Mac plays later by `speakerDelay`, so both are heard together. It has no effect on the iPhone.
@property (nonatomic, assign) BOOL waitsForSpeakers;

/// Opens the connection and starts playing as soon as enough has arrived.
- (void)play;

/**
 Closes the connection and throws away what was gathered.

 There is no holding a live stream: it goes on without whoever stopped listening, so what would be a
 pause elsewhere is this, followed by -play, which comes back in wherever the broadcast has got to. It
 also matters that the connection goes: a listener who has stopped listening is counted as one for as
 long as it stands.
 */
- (void)stop;

@end

NS_ASSUME_NONNULL_END
