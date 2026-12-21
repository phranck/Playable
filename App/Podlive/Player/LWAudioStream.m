//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Accelerate/Accelerate.h>
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>

#import "LWAudioStream.h"
#import "Podlive-Swift.h"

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

// How far a band falls back per reading when nothing is holding it up, as a share of what it had. A
// bar that follows the sound exactly flickers; this is what makes it drop rather than blink out.
static const float kSpectrumDecay = 0.6;

// Speech spreads its energy across several bands. Give quieter consonants room on
// the display and keep headroom above typical voiced peaks. This never scales PCM.
static const float kSpectrumFloorInDecibels = -60.0;
static const float kSpectrumCeilingInDecibels = -12.0;

@interface LWAudioStream () <NSURLSessionDataDelegate>
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong) NSURLSessionDataTask *task;

// Where the audio is actually fetched from, which is -url unless that named a playlist.
@property (nonatomic, strong) NSURL *address;
@property (nonatomic, strong) NSURLSessionDataTask *playlistTask;

@property (nonatomic, strong) AVAudioEngine *engine;
@property (nonatomic, strong) AVAudioPlayerNode *playerNode;
@property (nonatomic, strong) AVAudioFormat *streamFormat;
@property (nonatomic, strong) AVAudioFormat *playbackFormat;
@property (nonatomic, strong) AVAudioConverter *converter;
@property (atomic, strong) LWSpeechRepair *speechRepair;

@property (nonatomic, assign) AudioFileStreamID streamID;
@property (nonatomic, assign) NSUInteger scheduledPackets;
@property (nonatomic, assign) BOOL running;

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
    // Which bins each bar reads, as kSpectrumBandCount + 1 edges. Worked out once the sample rate is
    // known, because every one of them depends on it.
    NSUInteger _bandEdges[kSpectrumBandCount + 1];
}

- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (!self) return nil;

    _url = url;
    _volume = 1.0;
    _status = LWAudioStreamStatusIdle;
    _tapLock = NSLock.new;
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

    if (!LWNamesAPlaylist(self.url)) {
        self.address = self.url;
        [self openParser];
        [self openConnection];
        return;
    }

    @weakify(self);
    [self followPlaylist:^(NSURL *address, NSError *error) {
        @strongify(self);
        if (!self || !self.running) {
            return;
        }

        if (!address) {
            [self teardown];
            [self setStatus:LWAudioStreamStatusFailed error:error];
            return;
        }

        self.address = address;
        [self openParser];
        [self openConnection];
    }];
}

- (void)stop {
    [self teardown];
    [self setStatus:LWAudioStreamStatusIdle error:nil];
}

// MARK: - Custom Accessors

- (void)setVolume:(float)volume {
    _volume = MIN(MAX(volume, 0.0), 1.0);
    [self applyOutputVolume];
}

- (void)setLocalOutputSilenced:(BOOL)localOutputSilenced {
    _localOutputSilenced = localOutputSilenced;
    [self applyOutputVolume];
}

// The mixer is the last thing before the speakers and the only place the level is set, so silencing
// and the level are one decision rather than two that have to be kept in step.
- (void)applyOutputVolume {
    self.engine.mainMixerNode.outputVolume = (self.localOutputSilenced ? 0.0f : _volume);
}

// Both are stored under the tap's lock, because -updatePlaybackTap reads them to decide whether the
// tap is wanted and runs on a different thread from whoever sets them.

- (void)setSpectrumHandler:(void (^)(NSArray<NSNumber *> *))spectrumHandler {
    [self.tapLock lock];
    _spectrumHandler = [spectrumHandler copy];
    [self.tapLock unlock];

    [self updatePlaybackTap];
}

- (void)setAudioHandler:(void (^)(AVAudioPCMBuffer *))audioHandler {
    [self.tapLock lock];
    _audioHandler = [audioHandler copy];
    [self.tapLock unlock];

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
static BOOL LWNamesAPlaylist(NSURL *url) {
    let extension = url.pathExtension.lowercaseString;
    return [extension isEqualToString:@"m3u"] || [extension isEqualToString:@"pls"];
}

// The first address a playlist names. An .m3u is bare addresses with `#` for comments; a .pls is an ini
// file whose `FileN=` entries carry them. One pass reads both, because in either the answer is the
// first line that parses as an http address.
static NSURL *LWFirstAddressInPlaylist(NSData *data) {
    let text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
               ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];

    let whitespace = NSCharacterSet.whitespaceCharacterSet;
    for (NSString *rawLine in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        var line = [rawLine stringByTrimmingCharactersInSet:whitespace];
        if (line.length == 0 || [line hasPrefix:@"#"] || [line hasPrefix:@";"]) {
            continue;
        }

        // `File1=http://…` in a .pls. Anything else carrying an equals sign is one of that format's
        // settings, such as `NumberOfEntries`, rather than an address.
        let equals = [line rangeOfString:@"="];
        if (equals.location != NSNotFound) {
            if (![line.lowercaseString hasPrefix:@"file"]) {
                continue;
            }
            line = [[line substringFromIndex:NSMaxRange(equals)] stringByTrimmingCharactersInSet:whitespace];
        }

        let address = [NSURL URLWithString:line];
        if ([address.scheme.lowercaseString hasPrefix:@"http"]) {
            return address;
        }
    }

    return nil;
}

- (void)followPlaylist:(void (^)(NSURL *_Nullable address, NSError *_Nullable error))completion {
    let configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;

    // What stops an address that only looks like a playlist being read for ever: the extension is a
    // claim, the bytes are the truth, and an endless stream offers no end to wait for.
    configuration.timeoutIntervalForResource = kPlaylistDeadline;

    let session = [NSURLSession sessionWithConfiguration:configuration];
    let playlist = self.url;

    self.playlistTask = [session dataTaskWithURL:playlist completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }

        let address = LWFirstAddressInPlaylist(data);
        if (!address) {
            let reason = [NSString stringWithFormat:NSLocalizedString(@"“%@” names no stream that can be played.", @"Playback error"),
                          playlist.lastPathComponent];
            completion(nil, [NSError errorWithDomain:LWAudioStreamErrorDomain
                                                code:LWAudioStreamErrorPlaylistNamesNothing
                                            userInfo:@{ NSLocalizedDescriptionKey: reason }]);
            return;
        }

        completion(address, nil);
    }];

    [self.playlistTask resume];
    [session finishTasksAndInvalidate];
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

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)dataTask didReceiveData:(NSData *)data {
    if (!self.running || !self.streamID) {
        return;
    }

    [data enumerateByteRangesUsingBlock:^(const void *bytes, NSRange range, BOOL *stop) {
        AudioFileStreamParseBytes(self.streamID, (UInt32)range.length, bytes, 0);
    }];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (!self.running) {
        return;
    }

    // A stream that ends is a stream that broke: this source has no end of its own.
    [self teardown];
    [self setStatus:LWAudioStreamStatusFailed error:error];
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

- (void)openParser {
    AudioFileStreamOpen((__bridge void *)self,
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
        [self teardown];
        [self setStatus:LWAudioStreamStatusFailed error:nil];
        return;
    }

    self.speechRepair = LWSpeechRepair.new;
    self.converter = [[AVAudioConverter alloc] initFromFormat:self.streamFormat toFormat:self.playbackFormat];

    self.engine = AVAudioEngine.new;
    self.playerNode = AVAudioPlayerNode.new;
    [self.engine attachNode:self.playerNode];
    [self.engine connect:self.playerNode to:self.engine.mainMixerNode format:self.playbackFormat];
    [self applyOutputVolume];

    [self updatePlaybackTap];

    NSError *error = nil;
    if (![self.engine startAndReturnError:&error]) {
        [self teardown];
        [self setStatus:LWAudioStreamStatusFailed error:error];
    }
}

// Repair decoded PCM before scheduling so the speaker, AirPlay and spectrum share one signal.
- (void)playPackets:(const void *)inputData count:(UInt32)numberPackets bytes:(UInt32)numberBytes
       descriptions:(AudioStreamPacketDescription *)packetDescriptions {
    if (!self.converter || numberPackets == 0) {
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

    if (outcome == AVAudioConverterOutputStatus_Error || samples.frameLength == 0) {
        return;
    }

    let playback = [self.speechRepair process:samples enabled:self.exterminateEnabled];
    self.scheduledPackets += numberPackets;
    if (!playback) {
        return;
    }
    [self.playerNode scheduleBuffer:playback completionHandler:nil];

    // Only ever out of buffering, which is the one state that has not started yet. Asking the node
    // whether it is playing answers yes to a different question: a node that was paused a moment ago is
    // not playing either, and starting it again there is what made the pause button do nothing.
    if (self.status == LWAudioStreamStatusBuffering && self.scheduledPackets >= kPacketsBeforePlaying) {
        [self.playerNode play];
        [self setStatus:LWAudioStreamStatusPlaying error:nil];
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

    [self.playerNode removeTapOnBus:0];
    self.tapInstalled = NO;
    [self.engine stop];
    self.engine = nil;
    self.playerNode = nil;

    [self.tapLock unlock];

    self.converter = nil;
    self.speechRepair = nil;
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

    if (!self.playerNode) {
        [self.tapLock unlock];
        return;
    }

    let wanted = (self.spectrumHandler != nil || self.audioHandler != nil);
    if (wanted == self.tapInstalled) {
        [self.tapLock unlock];
        return;
    }

    if (!wanted) {
        [self.playerNode removeTapOnBus:0];
        self.tapInstalled = NO;
        [self.tapLock unlock];
        return;
    }

    if (!self.fftSetup) {
        self.fftSetup = vDSP_create_fftsetup((vDSP_Length)log2(kSpectrumWindowSize), kFFTRadix2);
    }

    [self prepareBandEdgesForSampleRate:self.playbackFormat.sampleRate];

    @weakify(self);
    [self.playerNode installTapOnBus:0
                          bufferSize:(AVAudioFrameCount)kSpectrumWindowSize
                              format:self.playbackFormat
                               block:^(AVAudioPCMBuffer *buffer, AVAudioTime *when) {
        @strongify(self);

        // Handed on before it is measured, because one of the two is carrying live audio to a speaker
        // and the other draws bars.
        let audioHandler = self.audioHandler;
        if (audioHandler) {
            audioHandler(buffer);
        }

        [self analyse:buffer];
    }];

    self.tapInstalled = YES;
    [self.tapLock unlock];
}

// MARK: - The spectrum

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

- (void)analyse:(AVAudioPCMBuffer *)buffer {
    let handler = self.spectrumHandler;
    if (!handler || !self.fftSetup || buffer.frameLength < kSpectrumWindowSize) {
        return;
    }

    let samples = buffer.floatChannelData[0];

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

        let previous = self.bands[band].floatValue * kSpectrumDecay;
        self.bands[band] = @(MAX(level, previous));
        [bands addObject:self.bands[band]];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        handler(bands);
    });
}

@end
