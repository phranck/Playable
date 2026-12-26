//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Accelerate/Accelerate.h>
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <mach/mach_time.h>
#import <stdatomic.h>

#import "LWAudioStream_Private.h"
#import "LWDelayLine.h"
#import "LWDelayUnit.h"
#import "LWSpeakerDelay.h"
#import "Macros.h"
#import "EXTScope.h"

// How many packets are gathered before the sound starts. An MP3 packet is 1152 frames, so at the usual
// rate this is a little over a second: enough that a hiccup on the way does not stop the sound at once,
// and little enough that pressing play does not feel like waiting.
static const NSUInteger kPacketsBeforePlaying = 48;

// A playlist is a handful of lines. Anything longer is not one, and reading it to the end would mean
// pulling an endless stream into memory whilst looking for a line break that never comes.
static const NSTimeInterval kPlaylistDeadline = 10.0;

// How wide the spectrum is. Sixteen bars is what a strip beside the cover art can show without any of
// them being a hair's breadth. A macro, because the band edges are an array on the object and a const
// variable is not a constant to C.
// Far more bands than any analyser draws at once. What is shown groups these down to whatever fits,
// so a wider row gets more bars rather than the same bars spread further apart.
#define kSpectrumBandCount 64

// What the bars cover. Below forty hertz a stream carries little and a desk speaker reproduces none of
// it, and above sixteen kilohertz the encoder has already cut everything away.
static const double kSpectrumLowestFrequency = 40.0;
static const double kSpectrumHighestFrequency = 16000.0;

// The window the transform reads at once. A power of two, and long enough that the lowest bands have
// something to measure. A macro, because it is the length of arrays on the stack and a const variable
// is not a constant to C.
#define kSpectrumWindowSize 1024

/// `AVAudioNode` accepts tap requests from 100 to 400 ms. FFT windows are independent.
static const NSTimeInterval kMinimumTapDuration = 0.1;

// What a band keeps of its height after a tenth of a second when nothing is holding it up. A bar that
// follows the sound exactly flickers; this is what makes it drop rather than blink out. It counts by
// time, because the number of readings in a second depends on the sample rate.
static const double kSpectrumDecay = 0.6, kSpectrumDecayTime = 0.1;

// Speech spreads its energy across several bands. Give quieter consonants room on
// the display and keep headroom above typical voiced peaks. This never scales PCM.
static const float kSpectrumFloorInDecibels = -60.0;
static const float kSpectrumCeilingInDecibels = -12.0;

/// Counts the buffers one node still has to play. The audio threads and the parser share it.
@interface LWBufferCount : NSObject {
@public
    atomic_long _waiting;
}
@end

@implementation LWBufferCount
@end

@interface LWAudioStream () <NSURLSessionDataDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSURLSessionDataTask *task;

// Where the audio is actually fetched from, which is -url unless that named a playlist.
@property (nonatomic, strong) NSURL *address;
@property (nonatomic, strong) NSURLSessionDataTask *playlistTask;

@property (nonatomic, strong) AVAudioEngine *engine;
@property (nonatomic, strong) AVAudioPlayerNode *playerNode;
/// Belongs to `playerNode`, so a late report of an earlier node counts nowhere.
@property (nonatomic, strong) LWBufferCount *bufferCount;
@property (nonatomic, strong) AVAudioFormat *streamFormat;
@property (nonatomic, strong) AVAudioFormat *playbackFormat;
@property (nonatomic, strong) AVAudioConverter *converter;

@property (nonatomic, assign) AudioFileStreamID streamID;
@property (nonatomic, assign) NSUInteger scheduledPackets;
@property (nonatomic, assign) BOOL running;

/// The render thread takes a strong snapshot without waiting for tap removal to finish.
@property (atomic, copy) void (^renderAudio)(AVAudioPCMBuffer *buffer);
/// A nil snapshot prevents FFT work even while another output needs the tap.
@property (atomic, copy) void (^renderSpectrum)(NSArray<NSNumber *> *bands);
/// How long the device takes from the time of a sample to its sound, in seconds.
@property (atomic) NSTimeInterval outputLatency;
/// Parser callbacks cannot close the parser until AudioFileStreamParseBytes returns.
@property (nonatomic, strong) NSError *decoderError;

// A node carries one tap per bus, and installing a second one throws rather than replacing the
// first. This is what says whether the one tap is standing.
@property (nonatomic, assign) BOOL tapInstalled;

// The tap is decided from two threads. The engine is built on the URL session's own queue, because
// the session is made with a nil delegate queue and the stream's format is not known until the first
// bytes arrive, and both handlers are set from the main thread whenever a window opens or a speaker
// is chosen. Without this, both threads read the flag as clear, both install, and the second throws
// an exception that AVFAudio does not catch.
@property (nonatomic, strong) NSLock *tapLock;

@property (nonatomic, assign) LWAudioStreamStatus status;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *bands;
@property (nonatomic, assign) FFTSetup fftSetup;
@end

@implementation LWAudioStream {
    /// Guards the four below. Unlike `tapLock` it is never held across the engine, so the thread of the tap may take it.
    NSLock *_delayLock;
    NSTimeInterval (^_speakerLatency)(void);
    LWSpeakerDelay *_speakers;
    LWDelayLine *_delayLine;
    BOOL _waitsForSpeakers;

    // Which bins each bar reads, as kSpectrumBandCount + 1 edges. Worked out once the sample rate is
    // known, because every one of them depends on it.
    NSUInteger _bandEdges[kSpectrumBandCount + 1];

    /// What a band keeps from one reading to the next.
    float _bandDecay;
    /// Only the render callback accumulates samples. A partial window spans consecutive buffers.
    float _spectrumSamples[kSpectrumWindowSize];
    /// Starts at zero and resets after each transform or a break in analysis.
    AVAudioFrameCount _spectrumFrames;
    /// A new subscription must never inherit samples from a previous listening interval.
    __weak id _windowOwner;
}

@synthesize volume = _volume;
@synthesize localOutputSilenced = _localOutputSilenced;

- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (!self) return nil;

    _url = url;
    _volume = 1.0;
    _status = LWAudioStreamStatusIdle;
    _tapLock = NSLock.new;
    _delayLock = NSLock.new;
    _bands = [NSMutableArray arrayWithCapacity:kSpectrumBandCount];
    for (NSUInteger index = 0; index < kSpectrumBandCount; index++) {
        [_bands addObject:@(0.0)];
    }

    return self;
}

- (void)dealloc {
    [self teardown];

    if (_fftSetup) {
        vDSP_destroy_fftsetup(_fftSetup);
    }
}

// MARK: - Playing

- (void)play {
    if (self.running) {
        return;
    }

    self.running = YES;
    self.scheduledPackets = 0;
    [self setStatus:LWAudioStreamStatusBuffering error:nil];

    if (![LWAudioStream namesPlaylist:self.url]) {
        [self connectToAddress:self.url];
        return;
    }

    @weakify(self);
    // A fast failure can tear down the task as soon as the resolver starts it.
    @synchronized (self) {
        self.playlistTask = [LWAudioStream resolvePlaylist:self.url completion:^(NSURL *address, NSError *error) {
            @strongify(self);
            @synchronized (self) {
                if (!self.running) return;
                if (address) [self connectToAddress:address];
                else [self failWithError:error];
            }
        }];
    }
}

- (void)stop {
    // A delegate callback can still be parsing bytes when cancellation begins.
    @synchronized (self) {
        [self teardown];
        [self setStatus:LWAudioStreamStatusIdle error:nil];
    }
}

// MARK: - Custom Accessors

/// Read the requested gain even when the local mixer is muted.
- (float)volume {
    [self.tapLock lock];
    let volume = _volume;
    [self.tapLock unlock];
    return volume;
}

- (void)setVolume:(float)volume {
    [self.tapLock lock];
    _volume = MIN(MAX(volume, 0.0), 1.0);
    [self applyOutputVolumeLocked];
    [self.tapLock unlock];
}

/// The routing preference also applies before a mixer exists.
- (BOOL)isLocalOutputSilenced {
    [self.tapLock lock];
    let silenced = _localOutputSilenced;
    [self.tapLock unlock];
    return silenced;
}

- (void)setLocalOutputSilenced:(BOOL)localOutputSilenced {
    [self.tapLock lock];
    _localOutputSilenced = localOutputSilenced;
    [self applyOutputVolumeLocked];
    [self.tapLock unlock];
}

- (NSTimeInterval (^)(void))speakerLatency {
    [_delayLock lock];
    let latency = _speakerLatency;
    [_delayLock unlock];
    return latency;
}

/// What was measured stays while there are speakers, however often the route is set.
- (void)setSpeakerLatency:(NSTimeInterval (^)(void))speakerLatency {
    [_delayLock lock];
    _speakerLatency = [speakerLatency copy];
    if (!speakerLatency) _speakers = nil;
    else if (!_speakers) _speakers = LWSpeakerDelay.new;
    [self applyDelayLocked];
    [_delayLock unlock];
}

- (NSTimeInterval)speakerDelay {
    [_delayLock lock];
    let delay = _speakers.seconds;
    [_delayLock unlock];
    return delay;
}

- (BOOL)waitsForSpeakers {
    [_delayLock lock];
    let waits = _waitsForSpeakers;
    [_delayLock unlock];
    return waits;
}

- (void)setWaitsForSpeakers:(BOOL)waitsForSpeakers {
    [_delayLock lock];
    _waitsForSpeakers = waitsForSpeakers;
    [self applyDelayLocked];
    [_delayLock unlock];
}

- (LWDelayLine *)newDelayLine {
#if TARGET_OS_OSX
    let line = LWDelayLine.new;
    [_delayLock lock];
    _delayLine = line;
    [self applyDelayLocked];
    [_delayLock unlock];
    return line;
#else
    return nil;
#endif
}

- (void)noteSamplesHeardAt:(NSTimeInterval)heard lasting:(NSTimeInterval)duration {
    let latency = self.speakerLatency;
    if (!latency) return;
    let seconds = latency();
    let reading = [AVAudioTime secondsForHostTime:mach_absolute_time()] + seconds - heard;
    [_delayLock lock];
    let changed = [_speakers noteReading:reading lasting:duration];
    if (changed) [self applyDelayLocked];
    let delay = _speakers.seconds;
    let waits = _waitsForSpeakers;
    [_delayLock unlock];
    if (changed) LWLogInfo(@"the speakers play %.3f s later than this Mac, which %@", delay, waits ? @"waits for them" : @"is silent");
}

/// Publication and all setters hold `tapLock` across the decision and the mixer write.
- (void)applyOutputVolumeLocked {
    self.engine.mainMixerNode.outputVolume = _localOutputSilenced ? 0.0f : _volume;
}

/// Everybody holds `_delayLock`.
- (void)applyDelayLocked { _delayLine.delay = _waitsForSpeakers ? _speakers.seconds : 0; }

/// The audio thread must never take the lock held across removeTapOnBus:.
- (void (^)(NSArray<NSNumber *> *))spectrumHandler { return self.renderSpectrum; }

- (void)setSpectrumHandler:(void (^)(NSArray<NSNumber *> *))spectrumHandler {
    self.renderSpectrum = spectrumHandler;
    [self updatePlaybackTap];
}

/// Snapshot the destination independently of the analyzer.
- (void (^)(AVAudioPCMBuffer *))audioHandler { return self.renderAudio; }

- (void)setAudioHandler:(void (^)(AVAudioPCMBuffer *))audioHandler {
    self.renderAudio = audioHandler;
    [self updatePlaybackTap];
}

- (void)setStatus:(LWAudioStreamStatus)status error:(NSError *)error {
    if (_status == status) {
        return;
    }

    _status = status;

    if (!self.statusHandler) {
        return;
    }

    let handler = self.statusHandler;
    dispatch_async(dispatch_get_main_queue(), ^{
        handler(status, error);
    });
}

// MARK: - Following a playlist

NSErrorDomain const LWAudioStreamErrorDomain = @"LWAudioStreamErrorDomain";

// StudioLink publishes every channel as an .m3u naming the real address, and the backend stores that
// rather than what stands behind it. A playlist carries no audio, so the parser finds nothing in it and
// the stream stops without having started. AVPlayer, which this class replaced, followed one by itself.
//
// .m3u8 is deliberately not here. That is HLS, where the file names segments rather than a stream, so
// following its first entry would fetch a few seconds of audio and stop.
+ (BOOL)namesPlaylist:(NSURL *)url {
    let extension = url.pathExtension.lowercaseString;
    return [extension isEqualToString:@"m3u"] || [extension isEqualToString:@"pls"];
}

#if !TARGET_OS_OSX
/**
 Identifies HLS without treating a manifest as a list of continuous streams.
 @param url Catalog, response or entry URL. The query is independent of the path.
 @returns `YES` for a `.m3u8` path regardless of case.
 */
+ (BOOL)namesHLSManifest:(NSURL *)url {
    return [url.pathExtension.lowercaseString isEqualToString:@"m3u8"];
}
#endif

#if !TARGET_OS_OSX
/**
 StudioLink serves its playlists over HTTPS but still names the stream with `http` and port 80.
 The playlist has just proven that the same host answers over HTTPS, so ask there instead.
 @param address Entry read from the playlist.
 @param playlist Final address of the playlist after redirects.
 @returns The secure address on the same host, or `address` unchanged.
 */
+ (NSURL *)securedAddress:(NSURL *)address fromPlaylist:(NSURL *)playlist {
    let plainPort = @80;
    let securePort = @443;
    if ([address.scheme caseInsensitiveCompare:@"http"] != NSOrderedSame ||
        [playlist.scheme caseInsensitiveCompare:@"https"] != NSOrderedSame ||
        !address.host.length || [address.host caseInsensitiveCompare:playlist.host ?: @""] != NSOrderedSame ||
        (address.port && ![address.port isEqualToNumber:plainPort]) ||
        (playlist.port && ![playlist.port isEqualToNumber:securePort])) return address;

    let components = [NSURLComponents componentsWithURL:address resolvingAgainstBaseURL:NO];
    components.scheme = @"https";
    components.port = nil;
    return components.URL;
}
#endif

+ (BOOL)acceptsURL:(NSURL *)url {
    /// Reject malformed hosts even when Foundation has escaped the original whitespace.
    let host = url.host.stringByRemovingPercentEncoding;
    return host.length && !url.user && !url.password &&
        [host rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound &&
#if TARGET_OS_OSX
        [@[@"http", @"https"] containsObject:url.scheme.lowercaseString] &&
#else
        [url.scheme.lowercaseString isEqualToString:@"https"] && ![self namesHLSManifest:url] &&
#endif
        (!url.port || (url.port.integerValue > 0 && url.port.integerValue <= UINT16_MAX));
}

/**
 Reads bare M3U addresses and PLS `FileN` entries with the same transport policy as the catalog.
 @param data Playlist bytes in UTF-8 or Latin-1.
 @param response The final response. An error document cannot authorize an iPhone switch.
 @returns The first usable address, or `nil` if the response contains no playable stream.
 */
+ (NSURL *)streamAddressInPlaylistData:(NSData *)data response:(NSURLResponse *)response {
    if (!data.length) return nil;
#if !TARGET_OS_OSX
    /// Only a successful HTTP response can identify the destination of a replacement.
    const NSInteger successClass = 2;
    const NSInteger codesPerClass = 100;
    if (![response isKindOfClass:NSHTTPURLResponse.class] ||
        ((NSHTTPURLResponse *)response).statusCode / codesPerClass != successClass ||
        [self namesHLSManifest:response.URL]) return nil;
#endif
    let text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
               ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];

    let whitespace = NSCharacterSet.whitespaceCharacterSet;
    /// Inspect the whole document before returning a URL. An HLS tag can follow a segment.
    let lines = [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    /// A declared PLS document supplies addresses only through numbered fields.
    BOOL isPLS = NO;
    for (NSString *rawLine in lines) {
        let line = [rawLine stringByTrimmingCharactersInSet:whitespace];
#if !TARGET_OS_OSX
        if ([line.uppercaseString hasPrefix:@"#EXT-X-"]) return nil;
#endif
        if ([line caseInsensitiveCompare:@"[playlist]"] == NSOrderedSame) isPLS = YES;
    }

    /// Match only the assignment prefix so every equals sign in the URL survives.
    static NSString *const fileAssignment = @"^File[1-9][0-9]*[ \t]*=";
    for (NSString *rawLine in lines) {
        var line = [rawLine stringByTrimmingCharactersInSet:whitespace];
        if (line.length == 0 || [line hasPrefix:@"#"] || [line hasPrefix:@";"]) {
            continue;
        }

        /// A bare M3U URL stays intact even when its query contains a `FileN` key.
        let field = [line rangeOfString:fileAssignment options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
        if (field.length) {
            line = [[line substringFromIndex:NSMaxRange(field)] stringByTrimmingCharactersInSet:whitespace];
        } else if (isPLS) {
            continue;
        }

        var address = [NSURL URLWithString:line];
#if !TARGET_OS_OSX
        address = [self securedAddress:address fromPlaylist:response.URL];
        // A later entry cannot override a blocked or unsupported first destination.
        if ([address.scheme.lowercaseString isEqualToString:@"http"] || [self namesHLSManifest:address]) return nil;
#endif
        if ([self acceptsURL:address]) {
#if !TARGET_OS_OSX
            // A nested playlist is not a resolved stream and would trigger another fetch.
            if ([self namesPlaylist:address]) return nil;
#endif
            return address;
        }
    }

    return nil;
}

+ (NSURLSessionDataTask *)resolvePlaylist:(NSURL *)playlist
                              completion:(void (^)(NSURL *_Nullable address, NSError *_Nullable error))completion {
    let configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;

    // What stops an address that only looks like a playlist being read for ever: the extension is a
    // claim, the bytes are the truth, and an endless stream offers no end to wait for.
    configuration.timeoutIntervalForResource = kPlaylistDeadline;

    let session = [NSURLSession sessionWithConfiguration:configuration];
    /// The caller owns cancellation even when no audio stream exists yet.
    let task = [session dataTaskWithURL:playlist completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }

        let address = [self streamAddressInPlaylistData:data response:response];
        if (!address) {
            let reason = [NSString stringWithFormat:
#if TARGET_OS_OSX
                          NSLocalizedString(@"“%@” names no stream that can be played.", @"Playback error"),
#else
                          NSLocalizedStringFromTable(@"“%@” names no stream that can be played.", @"Playback", @"Playback error"),
#endif
                          playlist.lastPathComponent];
            completion(nil, [NSError errorWithDomain:LWAudioStreamErrorDomain
                                                code:LWAudioStreamErrorPlaylistNamesNothing
                                            userInfo:@{ NSLocalizedDescriptionKey: reason }]);
            return;
        }

        completion(address, nil);
    }];

    [task resume];
    [session finishTasksAndInvalidate];
    return task;
}

// MARK: - The connection

- (void)openConnection {
    let configuration = NSURLSessionConfiguration.defaultSessionConfiguration;

    // An endless stream must not be held anywhere on the way, or what plays is minutes old and the
    // cache grows for as long as the broadcast lasts.
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalAndRemoteCacheData;
    configuration.URLCache = nil;

    self.session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:nil];
    self.task = [self.session dataTaskWithURL:self.address];
    [self.task resume];
}

/**
 Opens the parser before scheduling network work. A failed parser cannot consume any data.
 @param address Validated stream URL after optional playlist resolution.
 */
- (void)connectToAddress:(NSURL *)address {
    self.address = address;
    self.decoderError = nil;
    let result = [self openParser];
    if (result != noErr) {
        [self failWithError:[NSError errorWithDomain:NSOSStatusErrorDomain code:result userInfo:nil]];
        return;
    }
    [self openConnection];
}

/**
 Ends this attempt once, even if cancellation also delivers a completion.
 @param error Transport or decoder failure. Unexpected EOF may have no underlying error.
 */
- (void)failWithError:(NSError *)error {
    [self teardown];
    [self setStatus:LWAudioStreamStatusFailed error:error];
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    @synchronized (self) {
        if (dataTask != self.task || !self.streamID) return;
        /// Reject error documents before the audio parser tries to interpret them as MP3.
        let response = (NSHTTPURLResponse *)dataTask.response;
        if ([response isKindOfClass:NSHTTPURLResponse.class] && response.statusCode >= 400) {
            [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:nil]];
            return;
        }
        [data enumerateByteRangesUsingBlock:^(const void *bytes, NSRange range, BOOL *stop) {
            /// Callbacks report decoder failures synchronously during this call.
            let result = AudioFileStreamParseBytes(self.streamID, (UInt32)range.length, bytes, 0);
            if (![self finishParsingWithStatus:result]) *stop = YES;
        }];
    }
}

/**
 Closes a failed decoder only after the parser returns from all callbacks.
 @param result Parser status. A conversion can fail even when the parser returns `noErr`.
 @returns Whether the next byte range can be parsed.
 */
- (BOOL)finishParsingWithStatus:(OSStatus)result {
    if (!self.decoderError && result == noErr) return YES;
    [self failWithError:self.decoderError ?: [NSError errorWithDomain:NSOSStatusErrorDomain code:result userInfo:nil]];
    return NO;
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    @synchronized (self) {
        if (task == self.task) [self failWithError:error];
    }
}

// MARK: - Taking the stream apart

static void LWAudioStreamPropertyListener(void *clientData, AudioFileStreamID streamID,
                                           AudioFileStreamPropertyID propertyID, AudioFileStreamPropertyFlags *flags) {
    let stream = (__bridge LWAudioStream *)clientData;
    if (propertyID != kAudioFileStreamProperty_DataFormat) {
        return;
    }

    AudioStreamBasicDescription description = {0};
    UInt32 size = sizeof(description);
    if (AudioFileStreamGetProperty(streamID, kAudioFileStreamProperty_DataFormat, &size, &description) != noErr) {
        return;
    }

    [stream adoptStreamDescription:description];
}

static void LWAudioStreamPacketsListener(void *clientData, UInt32 numberBytes, UInt32 numberPackets,
                                          const void *inputData, AudioStreamPacketDescription *packetDescriptions) {
    let stream = (__bridge LWAudioStream *)clientData;

    [stream playPackets:inputData count:numberPackets bytes:numberBytes descriptions:packetDescriptions];
}

- (OSStatus)openParser {
    return AudioFileStreamOpen((__bridge void *)self,
                        LWAudioStreamPropertyListener,
                        LWAudioStreamPacketsListener,
                        kAudioFileMP3Type,
                        &_streamID);
}

// The format is not known until the first packets have been looked at, so the engine is built here
// rather than at the start.
- (void)adoptStreamDescription:(AudioStreamBasicDescription)description {
    if (self.streamFormat) {
        return;
    }

    self.streamFormat = [[AVAudioFormat alloc] initWithStreamDescription:&description];
    self.playbackFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:description.mSampleRate
                                                                        channels:MAX(description.mChannelsPerFrame, 1)];
    if (!self.streamFormat || !self.playbackFormat) {
        self.decoderError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotDecodeContentData userInfo:nil];
        return;
    }

    self.converter = [[AVAudioConverter alloc] initFromFormat:self.streamFormat toFormat:self.playbackFormat];
    if (!self.converter) {
        self.decoderError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotDecodeContentData userInfo:nil];
        return;
    }

    [self buildPlaybackGraph];
}

/// Allocate the graph only once the stream format and converter are ready.
- (void)buildPlaybackGraph {
    [self startEngine:AVAudioEngine.new playerNode:AVAudioPlayerNode.new];
}

/// Only the Mac plays together with AirPlay speakers and has to wait for them.
- (AVAudioUnit *)newDelayUnit {
    let line = [self newDelayLine];
    return line ? [LWDelayUnit nodeWithLine:line] : nil;
}

/**
 Builds the graph privately inside the parser's synchronized section. A handler can change
 during attachment. Publish only the connected graph and apply the latest settings together.
 @param engine Fresh engine for this attempt.
 @param node Unattached source for decoded PCM.
 */
- (void)startEngine:(AVAudioEngine *)engine playerNode:(AVAudioPlayerNode *)node {
    [engine attachNode:node];
    // Stands between the node and the mixer, so the tap reads the samples before they are held back.
    let delay = [self newDelayUnit];
    if (delay) {
        [engine attachNode:delay];
        [engine connect:node to:delay format:self.playbackFormat];
        [engine connect:delay to:engine.mainMixerNode format:self.playbackFormat];
    }
    else [engine connect:node to:engine.mainMixerNode format:self.playbackFormat];

    [self.tapLock lock];
    self.engine = engine;
    self.playerNode = node;
    self.bufferCount = LWBufferCount.new;
    [self applyOutputVolumeLocked];
    [self updatePlaybackTapLocked];
    /// Defer teardown until the parser returns, including when engine startup fails.
    NSError *error = nil;
    if (![engine startAndReturnError:&error]) {
        self.decoderError = error ?: [NSError errorWithDomain:NSOSStatusErrorDomain code:kAudio_ParamError userInfo:nil];
    }
    // Only a running engine knows its device, and the thread of the tap must not ask the engine.
    self.outputLatency = node.outputPresentationLatency;
    [self.tapLock unlock];
}

// Each batch of packets is turned into samples and handed to the node straight away. Nothing is kept
// back beyond what the node has not played yet, which is what keeps a live stream live.
- (void)playPackets:(const void *)inputData count:(UInt32)numberPackets bytes:(UInt32)numberBytes
       descriptions:(AudioStreamPacketDescription *)packetDescriptions {
    if (self.decoderError || !self.converter || numberPackets == 0) {
        return;
    }

    let compressed = [[AVAudioCompressedBuffer alloc] initWithFormat:self.streamFormat
                                                      packetCapacity:numberPackets
                                                   maximumPacketSize:numberBytes];
    memcpy(compressed.data, inputData, numberBytes);
    compressed.byteLength = numberBytes;
    compressed.packetCount = numberPackets;

    if (packetDescriptions && compressed.packetDescriptions) {
        memcpy(compressed.packetDescriptions, packetDescriptions, numberPackets * sizeof(AudioStreamPacketDescription));
    }

    let framesPerPacket = MAX(self.streamFormat.streamDescription->mFramesPerPacket, (UInt32)1152);
    let capacity = (AVAudioFrameCount)(numberPackets * framesPerPacket);
    let samples = [[AVAudioPCMBuffer alloc] initWithPCMFormat:self.playbackFormat frameCapacity:capacity];

    __block BOOL handedOver = NO;
    NSError *error = nil;
    let outcome = [self.converter convertToBuffer:samples error:&error withInputFromBlock:^AVAudioBuffer *(AVAudioPacketCount count, AVAudioConverterInputStatus *status) {
        if (handedOver) {
            *status = AVAudioConverterInputStatus_NoDataNow;
            return nil;
        }

        handedOver = YES;
        *status = AVAudioConverterInputStatus_HaveData;

        return compressed;
    }];

    if (outcome == AVAudioConverterOutputStatus_Error) {
        self.decoderError = error ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotDecodeContentData userInfo:nil];
        return;
    }
    // `InputRanDry` may still provide valid frames. An empty buffer waits for more packets.
    if (!samples.frameLength) return;

    let count = self.bufferCount;
    atomic_fetch_add(&count->_waiting, 1);
    @weakify(self);
    // Stopping the node calls this too, whilst the stream holds its locks, so the answer goes to the main thread.
    [self.playerNode scheduleBuffer:samples completionHandler:^{
        if (atomic_fetch_sub(&count->_waiting, 1) > 1) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            [self bufferDidRunDry:count];
        });
    }];
    self.scheduledPackets += numberPackets;

    // Only ever out of buffering, which is the one state that has not started yet. Asking the node
    // whether it is playing answers yes to a different question: a node that was paused a moment ago is
    // not playing either, and starting it again there is what made the pause button do nothing.
    if (self.status == LWAudioStreamStatusBuffering && self.scheduledPackets >= kPacketsBeforePlaying) {
        [self.playerNode play];
        [self setStatus:LWAudioStreamStatusPlaying error:nil];
    }
}

/**
 Gathers packets anew after everything that had arrived was played, although the connection still stands.
 @param count The count of the node that has nothing left. An earlier node changes nothing.
 */
- (void)bufferDidRunDry:(LWBufferCount *)count {
    @synchronized (self) {
        if (count != self.bufferCount || self.status != LWAudioStreamStatusPlaying || atomic_load(&count->_waiting) > 0) return;
        [self.playerNode pause];
        self.scheduledPackets = 0;
        [self setStatus:LWAudioStreamStatusBuffering error:nil];
    }
}

- (void)teardown {
    self.running = NO;

    [self.playlistTask cancel];
    self.playlistTask = nil;

    [self.task cancel];
    self.task = nil;
    [self.session invalidateAndCancel];
    self.session = nil;

    if (self.streamID) {
        AudioFileStreamClose(self.streamID);
        self.streamID = NULL;
    }

    // Under the same lock as the tap, because invalidating the session stops new delegate calls but
    // not one already in flight, and that one may be building the engine and installing a tap on the
    // node about to be released here.
    [self.tapLock lock];

    if (self.playerNode.isPlaying) {
        [self.playerNode stop];
    }

    if (self.tapInstalled) [self.playerNode removeTapOnBus:0];
    self.tapInstalled = NO;
    [self.engine stop];
    self.engine = nil;
    self.playerNode = nil;
    self.bufferCount = nil;

    [self.tapLock unlock];

    self.converter = nil;
    self.streamFormat = nil;
    self.playbackFormat = nil;
    self.scheduledPackets = 0;
}

// MARK: - The tap

/**
 Puts the one tap up, or takes it down, according to who is listening.

 Read from the node rather than from the packets, so what is handed on is what is heard. Both the
 analyser and whoever takes the audio read this same tap, because the node carries one per bus, and
 it stands whilst either of them wants it.

 Called whenever a handler is set as well as when the engine is built, because both handlers are set
 from outside at any moment: somebody opens the window whilst a podcast is running, or picks a
 speaker whilst it plays.

 Under the lock from end to end, because the engine is built on the URL session's queue and the
 handlers are set on the main thread. Deciding and acting have to be one step: two threads that each
 read the flag as clear both install, and the second throws.
 */
- (void)updatePlaybackTap {
    [self.tapLock lock];
    [self updatePlaybackTapLocked];
    [self.tapLock unlock];
}

/// Only graph publication and the synchronized handler update enter with `tapLock` held.
- (void)updatePlaybackTapLocked {
    if (!self.playerNode) return;
    let wanted = (self.spectrumHandler != nil || self.audioHandler != nil);
    if (wanted == self.tapInstalled) return;
    if (!wanted) {
        [self.playerNode removeTapOnBus:0];
        self.tapInstalled = NO;
        return;
    }

    [self prepareSpectrumForSampleRate:self.playbackFormat.sampleRate];

    /// The connected output bus already has its format. Round up to the minimum frame count.
    let frames = (AVAudioFrameCount)ceil(self.playbackFormat.sampleRate * kMinimumTapDuration);
    @weakify(self);
    [self.playerNode installTapOnBus:0
                          bufferSize:frames
                              format:nil
                               block:^(AVAudioPCMBuffer *buffer, AVAudioTime *when) {
        @strongify(self);

        // Handed on before it is measured, because one of the two is carrying live audio to a speaker
        // and the other draws bars.
        let audioHandler = self.audioHandler;
        if (audioHandler) {
            // The host time is when the device takes the first sample, not when this block runs.
            if (when.isHostTimeValid) {
                [self noteSamplesHeardAt:[AVAudioTime secondsForHostTime:when.hostTime] + self.outputLatency
                                 lasting:buffer.frameLength / buffer.format.sampleRate];
            }
            audioHandler(buffer);
        }

        [self analyse:buffer];
    }];

    self.tapInstalled = YES;
}

// MARK: - The spectrum

- (void)prepareSpectrumForSampleRate:(double)sampleRate {
    if (!self.fftSetup) {
        self.fftSetup = vDSP_create_fftsetup((vDSP_Length)log2(kSpectrumWindowSize), kFFTRadix2);
    }
    [self prepareBandEdgesForSampleRate:sampleRate];
    _bandDecay = (float)pow(kSpectrumDecay, kSpectrumWindowSize / sampleRate / kSpectrumDecayTime);
}

// The bars widen towards the top, because hearing does: the octave from 40 to 80 hertz is as much of a
// step as the one from 5000 to 10000. Each bar keeps at least one bin of its own, which the spacing on
// its own would not give it down at the bottom, where a whole octave fits between two bins and several
// bars would end up reading the same one.
- (void)prepareBandEdgesForSampleRate:(double)sampleRate {
    let binWidth = sampleRate / (double)kSpectrumWindowSize;
    let binCount = (NSUInteger)(kSpectrumWindowSize / 2);
    let highest = MIN(kSpectrumHighestFrequency, sampleRate / 2.0);

    // Bin zero holds the offset of the signal rather than any of its sound, so the first bar starts above it.
    NSUInteger lowestAvailable = 1;

    for (NSUInteger index = 0; index <= kSpectrumBandCount; index++) {
        let share = (double)index / (double)kSpectrumBandCount;
        let frequency = kSpectrumLowestFrequency * pow(highest / kSpectrumLowestFrequency, share);
        let edge = MIN(MAX((NSUInteger)(frequency / binWidth), lowestAvailable), binCount);

        _bandEdges[index] = edge;
        lowestAvailable = edge + 1;
    }
}

/**
 Consumes every frame in order, even when a tap buffer spans several transforms.
 @param buffer The complete PCM buffer already handed to the audio destination.
 */
- (void)analyse:(AVAudioPCMBuffer *)buffer {
    let handler = self.spectrumHandler;
    if (!handler || !self.fftSetup || !buffer.floatChannelData) return;
    if (_windowOwner != handler) {
        _windowOwner = handler;
        _spectrumFrames = 0;
        for (NSUInteger index = 0; index < kSpectrumBandCount; index++) self.bands[index] = @0;
    }
    /// Each transform consumes one consecutive window of the first channel.
    AVAudioFrameCount offset = 0;
    while (offset < buffer.frameLength && self.spectrumHandler == handler) {
        let count = MIN(buffer.frameLength - offset, kSpectrumWindowSize - _spectrumFrames);
        memcpy(_spectrumSamples + _spectrumFrames, buffer.floatChannelData[0] + offset, count * sizeof(float));
        _spectrumFrames += count;
        offset += count;
        if (_spectrumFrames == kSpectrumWindowSize) {
            _spectrumFrames = 0;
            [self analyseWindow:_spectrumSamples handler:handler];
        }
    }
}

/**
 Measures one complete FFT window. Queued results expire with their subscription.
 @param samples Exactly `kSpectrumWindowSize` consecutive samples.
 @param handler The active subscription at the start of the buffer.
 */
- (void)analyseWindow:(const float *)samples handler:(void (^)(NSArray<NSNumber *> *))handler {
    // A window keeps the ends of the excerpt from being read as a jump, which would smear energy
    // across every band.
    float windowed[kSpectrumWindowSize];
    float window[kSpectrumWindowSize];
    vDSP_hann_window(window, kSpectrumWindowSize, vDSP_HANN_NORM);
    vDSP_vmul(samples, 1, window, 1, windowed, 1, kSpectrumWindowSize);

    float real[kSpectrumWindowSize / 2];
    float imaginary[kSpectrumWindowSize / 2];
    DSPSplitComplex split = { .realp = real, .imagp = imaginary };
    vDSP_ctoz((DSPComplex *)windowed, 2, &split, 1, kSpectrumWindowSize / 2);
    vDSP_fft_zrip(self.fftSetup, &split, 1, (vDSP_Length)log2(kSpectrumWindowSize), kFFTDirection_Forward);

    // What comes out of the transform is not an amplitude: vDSP packs it, which doubles it, and the
    // window above has taken roughly half of it away again. Scaling by the window length puts the
    // figures back on the scale the samples were on, where 1 is as loud as the format goes.
    float scale = 1.0f / (float)kSpectrumWindowSize;
    vDSP_vsmul(split.realp, 1, &scale, split.realp, 1, kSpectrumWindowSize / 2);
    vDSP_vsmul(split.imagp, 1, &scale, split.imagp, 1, kSpectrumWindowSize / 2);

    float magnitudes[kSpectrumWindowSize / 2];
    vDSP_zvabs(&split, 1, magnitudes, 1, kSpectrumWindowSize / 2);

    NSMutableArray<NSNumber *> *bands = [NSMutableArray arrayWithCapacity:kSpectrumBandCount];
    for (NSUInteger band = 0; band < kSpectrumBandCount; band++) {
        let binCount = (NSUInteger)(kSpectrumWindowSize / 2);
        let lower = MIN(_bandEdges[band], binCount - 1);
        let upper = MIN(MAX(_bandEdges[band + 1], lower + 1), binCount);

        // Everything in the band added together, not averaged across it. A bar stands for how much
        // sound is in its stretch of the spectrum, and those stretches are deliberately unequal: the
        // topmost covers over a hundred bins and the lowest covers one, so an average would divide the
        // top of the strip into nothing and leave the last bars lying flat.
        float energy = 0.0;
        vDSP_svesq(&magnitudes[lower], 1, &energy, upper - lower);
        let loudness = sqrtf(energy);

        let decibels = 20.0 * log10f(MAX(loudness, 1e-7));
        let level = MIN(MAX((decibels - kSpectrumFloorInDecibels) / (kSpectrumCeilingInDecibels - kSpectrumFloorInDecibels), 0.0), 1.0);

        let previous = self.bands[band].floatValue * _bandDecay;
        self.bands[band] = @(MAX(level, previous));
        [bands addObject:self.bands[band]];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.spectrumHandler == handler) handler(bands);
    });
}

@end
