//
//  LWAudioStreamTapTests.m
//  The one tap a player node carries, decided from more than one thread.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import <mach/mach_time.h>

#import "LWAudioStream_Private.h"
#import "LWPrivateInterfaces.h"
#import "LWPlaybackSession.h"
#import "LWStatusMenuPlayerRow.h"
#import "LWStatusMenuViewController.h"
#import "LWSpectrumView.h"
#import "XCTestCase+Playable.h"

/// Feed synthetic playlist bytes straight to the production parser without a URL session.
@interface LWAudioStream (PlaylistFixture)
+ (NSURL *)streamAddressInPlaylistData:(NSData *)data response:(NSURLResponse *)response;
@end

/// Private entry points in `LWAudioStream.m` used by the in-memory graph and packet fixtures.
@interface LWAudioStream (SpectrumTests)
- (void)analyse:(AVAudioPCMBuffer *)buffer;
- (void)analyseWindow:(const float *)samples handler:(void (^)(NSArray<NSNumber *> *))handler;
- (void)buildPlaybackGraph;
- (void)startEngine:(AVAudioEngine *)engine playerNode:(AVAudioPlayerNode *)node;
- (void)playPackets:(const void *)data count:(UInt32)packets bytes:(UInt32)bytes descriptions:(AudioStreamPacketDescription *)descriptions;
- (BOOL)finishParsingWithStatus:(OSStatus)result;
@property (nonatomic, strong) AVAudioFormat *streamFormat;
@property (nonatomic, readonly) AVAudioFormat *playbackFormat;
@property (nonatomic, strong) AVAudioConverter *converter;
@property (nonatomic, readonly) NSError *decoderError;
@property (nonatomic, strong) NSLock *tapLock;
@end

/// Bind an isolated stream without opening a channel or reaching the Mac singleton.
@interface LWPlaybackSession (MenuFixture)
@property (nonatomic, strong) LWAudioStream *stream;
@end

/// Supply a detached spectrum view and private preferences without loading a cover.
@interface LWStatusMenuPlayerRow (MenuFixture)
@property (nonatomic, strong) LWPlaybackSession *session;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWSpectrumView *spectrumView;
@property (nonatomic, readonly) id spectrumWatcherToken;
- (void)setupNotifications;
@end

/// Exercise appearance transitions without creating a panel or loading the catalog.
@interface LWStatusMenuViewController (MenuFixture)
@property (nonatomic, weak) LWStatusMenuPlayerRow *playerRow;
@end

/// Record the lock boundary of mixer writes without waiting for a race to occur.
@interface LWObservedLock : NSLock
@property (nonatomic) BOOL held;
@end
@implementation LWObservedLock
- (void)lock { [super lock]; self.held = YES; }
- (void)unlock { self.held = NO; [super unlock]; }
@end

/// Records calls to the engine, node and mixer. It never creates an audio device.
@interface LWOfflineGraph : NSObject
/// Tests can change destinations between attachment and connection.
@property (nonatomic, copy) dispatch_block_t beforeConnection;
@property (nonatomic, strong) LWObservedLock *graphLock;
@property (nonatomic) BOOL attached;
@property (nonatomic) BOOL connected;
@property (nonatomic) BOOL invalidTap;
@property (nonatomic) BOOL unlockedWrite;
@property (nonatomic) NSUInteger installations;
@property (nonatomic) NSUInteger removals;
@property (nonatomic) AVAudioFrameCount requestedFrames;
@property (nonatomic) AVAudioFrameCount scheduledFrames;
/// What the node calls after each buffer, in the order they were scheduled.
@property (nonatomic, strong) NSMutableArray<dispatch_block_t> *completions;
@property (nonatomic) NSUInteger plays;
@property (nonatomic) NSUInteger pauses;
@property (nonatomic, copy) AVAudioNodeTapBlock tap;
/// How long the device takes from its clock to the sound.
@property (nonatomic) NSTimeInterval outputPresentationLatency;
@property (nonatomic) float outputVolume;
@property (nonatomic) float initialVolume;
@end

@implementation LWOfflineGraph
- (void)attachNode:(AVAudioNode *)node {
    self.attached = node == (id)self;
    if (self.beforeConnection) self.beforeConnection();
}
- (AVAudioMixerNode *)mainMixerNode { return (id)self; }
- (void)connect:(AVAudioNode *)node to:(AVAudioNode *)mixer format:(AVAudioFormat *)format {
    self.connected = self.attached && node == (id)self && mixer == (id)self && format.sampleRate > 0;
}
- (void)setOutputVolume:(float)volume {
    if (!self.graphLock.held || !self.connected) self.unlockedWrite = YES;
    _outputVolume = volume;
}
- (BOOL)startAndReturnError:(NSError **)error {
    self.initialVolume = self.outputVolume;
    return self.connected;
}
- (void)installTapOnBus:(AVAudioNodeBus)bus bufferSize:(AVAudioFrameCount)frames format:(AVAudioFormat *)format block:(AVAudioNodeTapBlock)tap {
    if (bus || format || !self.connected || self.tap || !self.graphLock.held) self.invalidTap = YES;
    self.requestedFrames = frames;
    self.installations++;
    self.tap = tap;
}
- (void)removeTapOnBus:(AVAudioNodeBus)bus {
    if (bus || !self.tap || !self.graphLock.held) self.invalidTap = YES;
    self.removals++;
    self.tap = nil;
}
- (void)scheduleBuffer:(AVAudioPCMBuffer *)buffer completionHandler:(AVAudioNodeCompletionHandler)completion {
    self.scheduledFrames += buffer.frameLength;
    if (completion) [self.completions addObject:[completion copy]];
}
- (void)play { self.plays++; }
- (void)pause { self.pauses++; }
- (BOOL)isPlaying { return NO; }
- (void)stop { self.connected = NO; }
@end

/// Preserve production setup and FFT processing while replacing hardware allocation.
@interface LWGraphStream : LWAudioStream
@property (nonatomic, strong) LWOfflineGraph *graph;
/// Count transforms at entry, even when their queued UI delivery would be suppressed.
@property (nonatomic) NSUInteger transforms;
@end
@implementation LWGraphStream
- (void)buildPlaybackGraph {
    [self startEngine:(id)self.graph playerNode:(id)self.graph];
}
- (AVAudioUnit *)newDelayUnit { return nil; }
- (void)analyseWindow:(const float *)samples handler:(void (^)(NSArray<NSNumber *> *))handler {
    self.transforms++;
    [super analyseWindow:samples handler:handler];
}
@end

/// Renders the real graph into memory. No device is opened, so nothing can be heard.
@interface LWRenderedStream : LWAudioStream
@property (nonatomic, strong) AVAudioEngine *rendering;
@end
@implementation LWRenderedStream
- (void)buildPlaybackGraph {
    self.rendering = AVAudioEngine.new;
    [self.rendering enableManualRenderingMode:AVAudioEngineManualRenderingModeOffline format:self.playbackFormat
                            maximumFrameCount:4096 error:NULL];
    [self startEngine:self.rendering playerNode:AVAudioPlayerNode.new];
}
@end

/// Drive the production packet path with a deterministic converter response.
@interface LWPacketConverter : NSObject
@property (nonatomic) AVAudioConverterOutputStatus outcome;
@property (nonatomic, strong) NSError *failure;
@property (nonatomic) AVAudioFrameCount frames;
@end
@implementation LWPacketConverter
- (AVAudioConverterOutputStatus)convertToBuffer:(AVAudioBuffer *)output error:(NSError **)error withInputFromBlock:(AVAudioConverterInputBlock)input {
    if (error) *error = self.failure;
    ((AVAudioPCMBuffer *)output).frameLength = self.frames;
    return self.outcome;
}
@end

/**
 The playback tap, which is where issue #108 crashed the application.

 A node carries one tap per bus and installing a second one throws rather than
 replacing the first, and the exception comes out of AVFAudio uncaught. The
 decision to install is made on the URL session's own queue, where the engine is
 built once the stream's format is known, and again on the main thread every
 time a handler is set. Both used to read one plain flag.
 */
@interface LWAudioStreamTapTests : XCTestCase
@end

@implementation LWAudioStreamTapTests

/// Linear PCM at 44100, stereo, which is what a player node renders.
static AudioStreamBasicDescription LWTestStreamDescription(void) {
    AudioStreamBasicDescription description = {0};
    description.mSampleRate = 44100;
    description.mFormatID = kAudioFormatLinearPCM;
    description.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    description.mChannelsPerFrame = 2;
    description.mBitsPerChannel = 32;
    description.mFramesPerPacket = 1;
    description.mBytesPerFrame = 8;
    description.mBytesPerPacket = 8;

    return description;
}

/// Return a private stream before graph creation so a test can interleave setup and controls.
- (LWGraphStream *)offlineStream {
    let stream = [[LWGraphStream alloc] initWithURL:[NSURL URLWithString:@"https://example.invalid/stream"]];
    stream.graph = LWOfflineGraph.new;
    stream.graph.graphLock = LWObservedLock.new;
    stream.graph.completions = NSMutableArray.new;
    stream.tapLock = stream.graph.graphLock;
    return stream;
}

/// Even the concurrent tap checks must run without starting a real engine.
- (LWGraphStream *)readyStream {
    let stream = [self offlineStream];
    [stream adoptStreamDescription:LWTestStreamDescription()];
    XCTAssertNil(stream.decoderError);
    XCTAssertTrue(stream.graph.connected);
    return stream;
}

/// Reproduce a destination change before connection. Only the connected node can see a tap.
- (void)testGraphPublishesConnectedNodeWithLatestMixerState {
    for (NSNumber *muted in @[@YES, @NO]) {
        let stream = [self offlineStream];
        let graph = stream.graph;
        stream.localOutputSilenced = !muted.boolValue;
        stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) {};
        @weakify(stream);
        graph.beforeConnection = ^{
            @strongify(stream);
            XCTAssertNil(stream.playerNode);
            stream.audioHandler = ^(AVAudioPCMBuffer *buffer) {};
            stream.spectrumHandler = nil;
            stream.volume = 0.25f;
            stream.localOutputSilenced = muted.boolValue;
            XCTAssertFalse(stream.tapInstalled);
        };
        AudioStreamBasicDescription description = LWTestStreamDescription();
        description.mSampleRate = 48000;
        [stream adoptStreamDescription:description];
        graph.beforeConnection = nil;
        XCTAssertTrue(graph.connected);
        XCTAssertEqual(graph.installations, 1U);
        XCTAssertEqual(graph.requestedFrames, 4800U);
        XCTAssertEqual(graph.initialVolume, muted.boolValue ? 0.0f : 0.25f);
        stream.localOutputSilenced = YES;
        stream.volume = 0.5f;
        XCTAssertEqual(graph.outputVolume, 0.0f);
        stream.localOutputSilenced = NO;
        XCTAssertEqual(graph.outputVolume, 0.5f);
        XCTAssertFalse(graph.unlockedWrite);
        [stream stop];
        stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) {};
        XCTAssertNil(stream.playerNode);
        XCTAssertEqual(graph.installations, 1U);
        XCTAssertEqual(graph.removals, 1U);
        XCTAssertFalse(graph.invalidTap);
    }
}

/// Four complete windows and the remaining 314 samples must all reach the analyzer.
- (void)testTapProcessesEveryWindowAndCarriesRemainder {
    let stream = [self readyStream];
    let graph = stream.graph;
    __block AVAudioFrameCount forwarded = 0;
    stream.audioHandler = ^(AVAudioPCMBuffer *buffer) { forwarded += buffer.frameLength; };
    let readings = [self expectationWithDescription:@"four silent windows and a signal across the boundary"];
    readings.expectedFulfillmentCount = 5;
    __block NSUInteger index = 0;
    stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) {
        let peak = [[bands valueForKeyPath:@"@max.self"] doubleValue];
        if (++index == 5) XCTAssertGreaterThan(peak, 0.0);
        else XCTAssertEqual(peak, 0.0);
        [readings fulfill];
    };
    XCTAssertFalse(graph.invalidTap);
    XCTAssertEqual(graph.requestedFrames, 4410U);
    XCTAssertNotNil(graph.tap);
    if (!graph.tap) return;
    /// Only the tail contains energy. The shorter second callback completes its window.
    let buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:stream.playbackFormat frameCapacity:4410];
    buffer.frameLength = buffer.frameCapacity;
    float *samples = buffer.floatChannelData[0];
    memset(samples, 0, buffer.frameLength * sizeof(float));
    /// A four-sample cycle stays inside the measured range at 11,025 Hz.
    const float cycle[] = {0, 1, 0, -1};
    for (NSUInteger frame = 4096; frame < buffer.frameLength; frame++) samples[frame] = cycle[frame % 4];
    let time = [AVAudioTime timeWithSampleTime:0 atRate:buffer.format.sampleRate];
    graph.tap(buffer, time);
    XCTAssertEqual(stream.transforms, 4U);
    buffer.frameLength = 710;
    graph.tap(buffer, time);
    XCTAssertEqual(stream.transforms, 5U);
    XCTAssertEqual(forwarded, 5120U);
    [self waitForExpectations:@[readings] timeout:5];
}

/// Everything played whilst the connection stands is a gap, and the sound comes back once enough is there.
- (void)testAnEmptyBufferGathersPacketsAgain {
    let stream = [self readyStream];
    let converter = LWPacketConverter.new;
    converter.outcome = AVAudioConverterOutputStatus_HaveData;
    converter.frames = 1152;
    stream.converter = (id)converter;
    AudioStreamBasicDescription compressed = {.mSampleRate = 44100, .mFormatID = kAudioFormatMPEGLayer3, .mChannelsPerFrame = 2, .mFramesPerPacket = 1152};
    stream.streamFormat = [[AVAudioFormat alloc] initWithStreamDescription:&compressed];
    [stream setValue:@(LWAudioStreamStatusBuffering) forKey:@"status"];
    let reports = NSMutableArray.new;
    stream.statusHandler = ^(LWAudioStreamStatus status, NSError *error) { [reports addObject:@(status)]; };
    static const float data[2] = {0};
    void (^settle)(void) = ^{ [self runQueuedWork]; };
    void (^arrive)(void) = ^{
        for (NSUInteger index = 0; index < 48; index++) [stream playPackets:data count:1 bytes:sizeof(data) descriptions:NULL];
        settle();
    };
    void (^finish)(NSUInteger) = ^(NSUInteger left) {
        while (stream.graph.completions.count > left) {
            stream.graph.completions.firstObject();
            [stream.graph.completions removeObjectAtIndex:0];
        }
        settle();
    };

    arrive();
    finish(1);
    XCTAssertEqualObjects(reports, @[@(LWAudioStreamStatusPlaying)]);
    finish(0);
    XCTAssertEqualObjects(reports.lastObject, @(LWAudioStreamStatusBuffering));
    XCTAssertEqual(stream.graph.pauses, 1U);
    arrive();
    XCTAssertEqualObjects(reports.lastObject, @(LWAudioStreamStatusPlaying));
    XCTAssertEqual(stream.graph.plays, 2U);

    [stream stop];
    settle();
    let count = reports.count;
    finish(0);
    XCTAssertEqual(reports.count, count, @"a closed stream reports nothing more");
}

/// The first frame of a click that leaves the engine, or -1 within the first five seconds.
- (NSInteger)frameHeardFrom:(LWRenderedStream *)stream {
    let output = [[AVAudioPCMBuffer alloc] initWithPCMFormat:stream.playbackFormat frameCapacity:4096];
    // Lets out what an earlier click left behind.
    for (NSInteger start = 0; start < 7 * 44100; start += 4096) [stream.rendering renderOffline:4096 toBuffer:output error:NULL];
    let click = [[AVAudioPCMBuffer alloc] initWithPCMFormat:stream.playbackFormat frameCapacity:100];
    click.frameLength = 100;
    for (AVAudioFrameCount frame = 0; frame < 100; frame++) {
        click.floatChannelData[0][frame] = click.floatChannelData[1][frame] = 0.5f;
    }
    [stream.playerNode stop];
    [stream.playerNode scheduleBuffer:click completionHandler:nil];
    [stream.playerNode play];
    for (NSInteger start = 0; start < 5 * 44100; start += output.frameLength) {
        if ([stream.rendering renderOffline:4096 toBuffer:output error:NULL] != AVAudioEngineManualRenderingStatusSuccess) return -1;
        for (AVAudioFrameCount frame = 0; frame < output.frameLength; frame++) {
            if (fabsf(output.floatChannelData[0][frame]) > 0.1f) return start + frame;
        }
    }
    return -1;
}

/// The speakers get the samples at once, and this Mac plays them later by what was measured.
- (void)testThisMacWaitsForTheSpeakersEvenLongerThanTwoSeconds {
    let stream = [[LWRenderedStream alloc] initWithURL:[NSURL URLWithString:@"https://example.invalid/stream"]];
    stream.speakerLatency = ^{ return 4.2; };
    stream.waitsForSpeakers = YES;
    [stream adoptStreamDescription:LWTestStreamDescription()];
    XCTAssertNil(stream.decoderError);
    if (stream.decoderError) return;
    XCTAssertEqualWithAccuracy([self frameHeardFrom:stream], 2.5 * 44100, 20, @"the guess holds until something is measured");
    [stream noteSamplesHeardAt:[AVAudioTime secondsForHostTime:mach_absolute_time()] lasting:0.1];
    XCTAssertEqualWithAccuracy([self frameHeardFrom:stream], 4.2 * 44100, 200);
    stream.waitsForSpeakers = NO;
    XCTAssertEqualWithAccuracy([self frameHeardFrom:stream], 0, 20);
    [stream stop];
}

/// A tap hands out samples that were rendered a while ago and says when they are heard.
- (void)testTheDelayIsTheTimeBetweenThisMacAndTheSpeakers {
    let stream = [self offlineStream];
    let graph = stream.graph;
    graph.outputPresentationLatency = 0.15;
    __block NSTimeInterval latency = NAN;
    let calls = NSMutableString.string;
    stream.speakerLatency = ^{
        [calls appendString:@"asked "];
        return latency;
    };
    stream.audioHandler = ^(AVAudioPCMBuffer *buffer) { [calls appendString:@"written "]; };
    [stream adoptStreamDescription:LWTestStreamDescription()];
    let buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:stream.playbackFormat frameCapacity:4410];
    buffer.frameLength = 4410;
    // Heard by the device this many seconds from now.
    void (^deliver)(NSTimeInterval) = ^(NSTimeInterval ahead) {
        let when = [AVAudioTime hostTimeForSeconds:[AVAudioTime secondsForHostTime:mach_absolute_time()] + ahead];
        graph.tap(buffer, [AVAudioTime timeWithHostTime:when]);
    };
    deliver(-0.08);
    XCTAssertEqual(stream.speakerDelay, 2.5);
    latency = 2.58;
    graph.tap(buffer, [AVAudioTime timeWithSampleTime:0 atRate:44100]);
    XCTAssertEqual(stream.speakerDelay, 2.5, @"without a host time nothing is known");
    deliver(-0.08);
    XCTAssertEqualWithAccuracy(stream.speakerDelay, 2.58 + 0.08 - 0.15, 0.005);
    XCTAssertEqualObjects(calls, @"asked written written asked written ");

    // The reserve has grown. A route that is set again starts nothing anew.
    latency = 3.1;
    stream.speakerLatency = ^{ return latency; };
    for (NSUInteger i = 0; i < 10; i++) deliver(-0.08);
    XCTAssertEqualWithAccuracy(stream.speakerDelay, 3.1 + 0.08 - 0.15, 0.005);
    stream.speakerLatency = nil;
    XCTAssertEqual(stream.speakerDelay, 0);
    [stream stop];
}

/// The choice counts from the first bar on, and a new one at once, also whilst the menu is open.
- (void)testTheMenuDrawsItsBarsInTheChosenStyle {
    let suite = NSUUID.UUID.UUIDString;
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    defaults.spectrumStyle = LWSpectrumStyleFromTheMiddle;
    let row = LWStatusMenuPlayerRow.new;
    row.session = LWPlaybackSession.new;
    row.defaults = defaults;
    let bars = [[LWSpectrumView alloc] initWithFrame:NSMakeRect(0, 0, 60, 40)];
    bars.tintColor = NSColor.redColor;
    row.spectrumView = bars;
    [row setupNotifications];
    row.panelVisible = YES;
    bars.bands = @[@0.4, @0.4, @0.4];

    CGFloat (^inkAt)(NSInteger) = ^(NSInteger height) {
        let picture = [bars bitmapImageRepForCachingDisplayInRect:bars.bounds];
        [bars cacheDisplayInRect:bars.bounds toBitmapImageRep:picture];
        let scale = picture.pixelsHigh / 40;
        return [picture colorAtX:30 * scale y:(40 - height) * scale].alphaComponent;
    };
    XCTAssertEqual(inkAt(2), 0);
    XCTAssertGreaterThan(inkAt(22), 0.5);
    defaults.spectrumStyle = LWSpectrumStyleFromTheFloor;
    XCTAssertGreaterThan(inkAt(2), 0.5);
    XCTAssertGreaterThan(inkAt(12), 0.5);
    XCTAssertEqual(inkAt(22), 0);
    row.panelVisible = NO;
}

/// A retained menu row must release FFT demand while the output keeps its single tap.
- (void)testMenuVisibilityAndPreferenceStopFFTWhileAudioContinues {
    let suite = NSUUID.UUID.UUIDString;
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    let stream = [self readyStream];
    let session = LWPlaybackSession.new;
    session.stream = stream;
    __block NSUInteger forwarded = 0;
    stream.audioHandler = ^(AVAudioPCMBuffer *buffer) { forwarded++; };
    let row = LWStatusMenuPlayerRow.new;
    row.session = session;
    row.defaults = defaults;
    row.spectrumView = LWSpectrumView.new;
    [row setupNotifications];
    let menu = LWStatusMenuViewController.new;
    menu.playerRow = row;
    [menu viewDidAppear];
    XCTAssertNotNil(row.spectrumWatcherToken);
    let deliver = stream.spectrumHandler;
    XCTAssertNotNil(deliver);
    let tap = stream.graph.tap;
    XCTAssertNotNil(tap);
    if (!tap || !deliver) return;
    let buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:stream.playbackFormat frameCapacity:1024];
    buffer.frameLength = buffer.frameCapacity;
    memset(buffer.floatChannelData[0], 0, buffer.frameLength * sizeof(float));
    let time = [AVAudioTime timeWithSampleTime:0 atRate:buffer.format.sampleRate];
    tap(buffer, time);
    XCTAssertEqual(stream.transforms, 1U);
    deliver(@[@1]);
    XCTAssertEqual(row.spectrumView.bands.count, 1U);
    [menu viewWillDisappear];
    XCTAssertNil(stream.spectrumHandler);
    defaults.showsSpectrumAnalyzer = NO;
    tap(buffer, time);
    deliver(@[@1]);
    XCTAssertEqual(row.spectrumView.bands.count, 0U);
    defaults.showsSpectrumAnalyzer = YES;
    XCTAssertNil(row.spectrumWatcherToken);
    tap(buffer, time);
    [menu viewDidAppear];
    XCTAssertNotNil(stream.spectrumHandler);
    defaults.showsSpectrumAnalyzer = NO;
    XCTAssertNil(stream.spectrumHandler);
    XCTAssertTrue(row.spectrumView.hidden);
    tap(buffer, time);
    XCTAssertEqual(stream.transforms, 1U);
    defaults.showsSpectrumAnalyzer = YES;
    tap(buffer, time);
    XCTAssertEqual(stream.transforms, 2U);
    XCTAssertEqual(forwarded, 5U);
    XCTAssertEqual(stream.graph.installations, 1U);
    XCTAssertEqual(stream.graph.removals, 0U);
    [menu viewWillDisappear];
    stream.audioHandler = nil;
    XCTAssertFalse(stream.tapInstalled);
    XCTAssertFalse(stream.graph.invalidTap);
}

/// A compressed packet exercises the real conversion branch. Its bytes never reach a codec.
- (LWGraphStream *)streamWithConverter:(LWPacketConverter *)converter {
    let stream = [self readyStream];
    AudioStreamBasicDescription mp3 = {0};
    mp3.mFormatID = kAudioFormatMPEGLayer3;
    mp3.mFramesPerPacket = 1152;
    mp3.mChannelsPerFrame = stream.playbackFormat.channelCount;
    mp3.mSampleRate = stream.playbackFormat.sampleRate;
    stream.streamFormat = [[AVAudioFormat alloc] initWithStreamDescription:&mp3];
    stream.converter = (id)converter;
    return stream;
}

/// The decoder records the failure synchronously but cannot tear down during the parser callback.
- (void)testConverterFailureIsReportedAfterParsing {
    for (NSNumber *providesError in @[@YES, @NO]) {
        let converter = LWPacketConverter.new;
        converter.outcome = AVAudioConverterOutputStatus_Error;
        if (providesError.boolValue) converter.failure = [NSError errorWithDomain:NSOSStatusErrorDomain code:kAudio_ParamError userInfo:nil];
        let stream = [self streamWithConverter:converter];
        let reported = [self expectationWithDescription:@"one terminal decoder error"];
        stream.statusHandler = ^(LWAudioStreamStatus status, NSError *error) {
            XCTAssertEqual(status, LWAudioStreamStatusFailed);
            if (converter.failure) XCTAssertEqual(error, converter.failure);
            else XCTAssertEqual(error.code, NSURLErrorCannotDecodeContentData);
            [reported fulfill];
        };
        const uint8_t packet = 0;
        [stream playPackets:&packet count:1 bytes:sizeof(packet) descriptions:NULL];
        XCTAssertNotNil(stream.decoderError);
        XCTAssertTrue(stream.graph.connected);
        XCTAssertFalse([stream finishParsingWithStatus:noErr]);
        XCTAssertFalse(stream.graph.connected);
        XCTAssertEqual(stream.graph.scheduledFrames, 0U);
        [self waitForExpectations:@[reported] timeout:5];
    }
}

/// Temporary input starvation waits for data and schedules every valid partial frame.
- (void)testConverterInputRanDryPreservesPartialFrames {
    let converter = LWPacketConverter.new;
    converter.outcome = AVAudioConverterOutputStatus_InputRanDry;
    let stream = [self streamWithConverter:converter];
    const uint8_t packet = 0;
    [stream playPackets:&packet count:1 bytes:sizeof(packet) descriptions:NULL];
    XCTAssertTrue([stream finishParsingWithStatus:noErr]);
    XCTAssertEqual(stream.graph.scheduledFrames, 0U);
    converter.frames = 17;
    [stream playPackets:&packet count:1 bytes:sizeof(packet) descriptions:NULL];
    XCTAssertTrue([stream finishParsingWithStatus:noErr]);
    XCTAssertEqual(stream.graph.scheduledFrames, converter.frames);
    XCTAssertNil(stream.decoderError);
    XCTAssertTrue(stream.graph.connected);
}

/// Only numbered PLS fields supply addresses. Mac playback accepts HTTP with the original query.
- (void)testMacPLSRequiresNumberedFileAndPreservesHTTPQuery {
    /// The parser receives a local response object and never opens the playlist.
    let playlist = [NSURL URLWithString:@"http://example.invalid/live.pls"];
    let response = [[NSHTTPURLResponse alloc] initWithURL:playlist statusCode:200 HTTPVersion:nil headerFields:nil];
    /// A misleading field can precede the real stream or be the only field in the file.
    let metadata = @"[playlist]\r\nFileName=http://example.invalid/wrong\r\n";
    XCTAssertNil([LWAudioStream streamAddressInPlaylistData:[metadata dataUsingEncoding:NSUTF8StringEncoding] response:response]);
    /// Only the first equals sign separates the key and the signed address.
    let expected = @"http://example.invalid/audio?token=a=b&live=1";
    let body = [metadata stringByAppendingFormat:@"File1=%@\r\nNumberOfEntries=1\r\nVersion=2", expected];
    let address = [LWAudioStream streamAddressInPlaylistData:[body dataUsingEncoding:NSUTF8StringEncoding] response:response];
    XCTAssertEqualObjects(address.absoluteString, expected);
}

/// The Mac transport retains HTTP support for both catalog and playlist addresses.
- (void)testMacAcceptsHTTPStreamsAndPlaylists {
    XCTAssertTrue([LWAudioStream acceptsURL:[NSURL URLWithString:@"http://example.invalid/audio"]]);
    XCTAssertTrue([LWAudioStream acceptsURL:[NSURL URLWithString:@"http://example.invalid/live.m3u"]]);
}

- (void)testSpeechSpectrumShowsQuietVoicesAndLeavesSilenceAtRest {
    let stream = [self readyStream];
    let format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:44100 channels:2];
    let buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:1024];
    buffer.frameLength = 1024;
    let readings = [self expectationWithDescription:@"silence and voice"];
    readings.expectedFulfillmentCount = 2;
    __block NSUInteger index = 0;
    stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) {
        let peak = [[bands valueForKeyPath:@"@max.self"] doubleValue];
        if (index++ == 0) {
            XCTAssertEqual(peak, 0.0);
        } else {
            XCTAssertGreaterThan(peak, 0.5);
            XCTAssertLessThan(peak, 0.85);
        }
        [readings fulfill];
    };
    float *samples = buffer.floatChannelData[0];
    memset(samples, 0, 1024 * sizeof(float));
    [stream analyse:buffer];
    for (NSUInteger frame = 0; frame < 1024; frame++) {
        samples[frame] = 0.05 * sin(2 * M_PI * 4 * frame / 1024);
    }
    [stream analyse:buffer];
    [self waitForExpectations:@[readings] timeout:5];
}

// MARK: - What the flag is for

/// Bars that fall with every window instead of with the time look restless, the more so the higher the rate.
- (void)testBandsFallAtTheSamePaceWithEverySampleRate {
    for (NSNumber *rate in @[@22050, @44100, @48000]) {
        LWAudioStream *stream = [[LWAudioStream alloc] initWithURL:[NSURL URLWithString:@"https://example.invalid/stream.mp3"]];
        [stream prepareSpectrumForSampleRate:rate.doubleValue];
        let readings = [NSMutableArray<NSNumber *> new];
        stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) { [readings addObject:[bands valueForKeyPath:@"@max.self"]]; };
        AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:rate.doubleValue channels:1];
        AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:5 * 1024];
        buffer.frameLength = buffer.frameCapacity;
        for (NSUInteger frame = 0; frame < buffer.frameLength; frame++) {
            buffer.floatChannelData[0][frame] = frame < 1024 ? (float)(0.5 * sin(2 * M_PI * 1000 * frame / rate.doubleValue)) : 0;
        }
        [stream analyse:buffer];
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        XCTAssertEqual(readings.count, 5U);
        // Four windows later, as the time they took allows.
        let expected = pow(0.6, 4 * 1024 / rate.doubleValue / 0.1);
        XCTAssertEqualWithAccuracy(readings.lastObject.doubleValue / readings.firstObject.doubleValue, expected, 0.001);
    }
}

- (void)testATapStandsWhileAHandlerWantsItAndGoesWhenNobodyDoes {
    let stream = [self readyStream];
    XCTAssertFalse(stream.tapInstalled, @"nothing has asked for one yet");

    stream.audioHandler = ^(AVAudioPCMBuffer *buffer) {};
    XCTAssertTrue(stream.tapInstalled);

    // Still wanted by the other handler, so it stays rather than being taken
    // down and put back.
    stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) {};
    XCTAssertTrue(stream.tapInstalled);

    stream.audioHandler = nil;
    XCTAssertTrue(stream.tapInstalled, @"the spectrum still wants it");

    stream.spectrumHandler = nil;
    XCTAssertFalse(stream.tapInstalled);
}

- (void)testAskingForTheSameStateTwiceDoesNotInstallASecondTap {
    let stream = [self readyStream];

    stream.audioHandler = ^(AVAudioPCMBuffer *buffer) {};

    // The second install is the one that throws, so this is the plain form of
    // the crash: no concurrency, just the decision made twice.
    XCTAssertNoThrow([stream updatePlaybackTap]);
    XCTAssertNoThrow([stream updatePlaybackTap]);
    XCTAssertTrue(stream.tapInstalled);
    XCTAssertEqual(stream.graph.installations, 1U);
    XCTAssertFalse(stream.graph.invalidTap);
}

// MARK: - The race that crashed it

- (void)testTheTapSurvivesTwoThreadsDecidingAtOnce {
    // The graph records out-of-order and duplicate tap calls across both handler queues.
    let stream = [self readyStream];
    let rounds = 400;

    let finished = [self expectationWithDescription:@"both threads are done"];
    finished.expectedFulfillmentCount = 2;

    let audio = dispatch_queue_create("test.audio.handler", DISPATCH_QUEUE_SERIAL);
    let spectrum = dispatch_queue_create("test.spectrum.handler", DISPATCH_QUEUE_SERIAL);

    dispatch_async(audio, ^{
        for (NSInteger round = 0; round < rounds; round++) {
            stream.audioHandler = (round % 2 == 0) ? ^(AVAudioPCMBuffer *buffer) {} : nil;
        }
        [finished fulfill];
    });

    dispatch_async(spectrum, ^{
        for (NSInteger round = 0; round < rounds; round++) {
            stream.spectrumHandler = (round % 2 == 0) ? ^(NSArray<NSNumber *> *bands) {} : nil;
        }
        [finished fulfill];
    });

    [self waitForExpectations:@[finished] timeout:30];

    // Whatever order they landed in, the flag and the node agree at the end.
    stream.audioHandler = nil;
    stream.spectrumHandler = nil;
    XCTAssertFalse(stream.tapInstalled);
    XCTAssertFalse(stream.graph.invalidTap);
    XCTAssertEqual(stream.graph.installations, stream.graph.removals);
}

- (void)testTearingDownWhilstTheTapIsBeingDecidedDoesNotCrash {
    // The second half of the same defect. Invalidating the session stops new
    // delegate calls but not one already running, so teardown can reach the
    // node whilst another thread is installing on it.
    let rounds = 60;
    let finished = [self expectationWithDescription:@"the streams are gone"];
    finished.expectedFulfillmentCount = rounds;

    let stopping = dispatch_queue_create("test.teardown", DISPATCH_QUEUE_CONCURRENT);

    for (NSInteger round = 0; round < rounds; round++) {
        let stream = [self readyStream];

        dispatch_async(stopping, ^{
            stream.audioHandler = ^(AVAudioPCMBuffer *buffer) {};
            [stream stop];
            XCTAssertFalse(stream.graph.invalidTap);
            XCTAssertEqual(stream.graph.installations, stream.graph.removals);
            [finished fulfill];
        });

        stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) {};
    }

    [self waitForExpectations:@[finished] timeout:60];
}

@end
