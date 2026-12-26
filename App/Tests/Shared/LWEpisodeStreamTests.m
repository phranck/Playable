//
//  LWEpisodeStreamTests.m
//  A muted episode from a server inside of the test.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWAudioFile.h"
#import "LWEpisodeStream.h"
#import "LWFeed.h"
#import "LWTestAudio.h"
#import "LWWebLoader.h"

@interface LWEpisodeStreamTests : XCTestCase
@property (nonatomic, strong) LWWebLoader *loader;
@property (nonatomic, strong) LWEpisodeStream *stream;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *reported;
@property (nonatomic, strong) NSError *error;
@end

@implementation LWEpisodeStreamTests

- (void)setUp {
    [super setUp];
    self.reported = NSMutableArray.new;
    self.loader = [[LWWebLoader alloc] initWithConfiguration:LWTestServer.configuration isLocal:^BOOL(NSString *host) { return NO; }];
}

- (void)tearDown {
    [self.stream stop];
    self.stream = nil;
    [self.loader close];
    LWTestServer.handler = nil;
    [super tearDown];
}

/// Serves an episode of this length.
- (void)serve:(NSTimeInterval)seconds { [self serveFile:[LWTestAudio toneOf:seconds]]; }

- (void)serveFile:(NSData *)file {
    LWTestServer.handler = ^(NSURLRequest *request) { return [LWTestAudio answerWithFile:file forRequest:request]; };
}

- (void)playFrom:(NSTimeInterval)position address:(NSString *)address {
    self.stream = [[LWEpisodeStream alloc] initWithURL:[NSURL URLWithString:address] position:position loader:self.loader];
    self.stream.volume = 0;
    __weak LWEpisodeStreamTests *weakSelf = self;
    self.stream.statusHandler = ^(LWAudioStreamStatus status, NSError *error) {
        [weakSelf.reported addObject:@(status)];
        weakSelf.error = error;
    };
    [self.stream play];
}

- (void)waitUntil:(BOOL (^)(void))condition {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!condition() && end.timeIntervalSinceNow > 0) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    XCTAssertTrue(condition());
}

- (void)settle:(NSTimeInterval)seconds { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }
- (void)waitFor:(LWAudioStreamStatus)status { [self waitUntil:^{ return (BOOL)(self.stream.status == status); }]; }

- (void)testItBeginsWhereItIsToldAndKnowsItsLength {
    [self serve:60];
    [self playFrom:30 address:@"https://example.com/a.mp3"];
    XCTAssertEqual(self.stream.position, 30);
    [self waitFor:LWAudioStreamStatusPlaying];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 30.2); }];
    XCTAssertLessThan(self.stream.position, 33);
    XCTAssertEqualWithAccuracy(self.stream.length, 60, 0.1);
    XCTAssertEqualObjects(self.reported, (@[@(LWAudioStreamStatusBuffering), @(LWAudioStreamStatusPlaying)]));
}

- (void)testAPauseHoldsThePositionAndAJumpMovesItAtOnce {
    [self serve:60];
    [self playFrom:0 address:@"https://example.com/a.mp3"];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 0.2); }];
    [self.stream pause];
    NSTimeInterval held = self.stream.position;
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    XCTAssertEqualWithAccuracy(self.stream.position, held, 0.1);
    XCTAssertEqual(self.stream.status, LWAudioStreamStatusIdle);

    [self.stream jumpTo:45];
    XCTAssertEqual(self.stream.position, 45);
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
    XCTAssertEqualWithAccuracy(self.stream.position, 45, 0.05);
    XCTAssertEqual(self.stream.status, LWAudioStreamStatusIdle);

    [self.stream play];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 45.2); }];
    XCTAssertEqual(self.stream.status, LWAudioStreamStatusPlaying);
}

- (void)testWithSpeakersThePositionIsWhatIsHeard {
    [self serve:60];
    [self playFrom:20 address:@"https://example.com/a.mp3"];
    self.stream.speakerLatency = ^{ return 2.0; };
    [self waitFor:LWAudioStreamStatusPlaying];
    [self settle:0.5];
    XCTAssertEqual(self.stream.position, 20, @"the speakers have not begun yet");
    [self waitUntil:^{ return (BOOL)(self.stream.position > 20.3); }];
    XCTAssertLessThan(self.stream.position, 21);
}

static float LWLoudest(AVAudioPCMBuffer *buffer) {
    float loudest = 0;
    for (AVAudioFrameCount i = 0; i < buffer.frameLength; i++) loudest = MAX(loudest, fabsf(buffer.floatChannelData[0][i]));
    return loudest;
}

/// The speakers of this test play the first sample 2.7 seconds after they received it, and everything after it without a gap.
- (void)testThePositionIsWhereTheSpeakersAre {
    [self serve:60];
    NSLock *lock = NSLock.new;
    __block NSTimeInterval began = 0;
    __block double seconds = 0, silence = -1;
    NSTimeInterval (^now)(void) = ^{ return NSProcessInfo.processInfo.systemUptime; };
    self.stream = [[LWEpisodeStream alloc] initWithURL:[NSURL URLWithString:@"https://example.com/a.mp3"] position:20 loader:self.loader];
    self.stream.volume = 0;
    self.stream.speakerLatency = ^NSTimeInterval {
        [lock lock];
        NSTimeInterval latency = began ? began + seconds - now() : 2.7;
        [lock unlock];
        return latency;
    };
    self.stream.audioHandler = ^(AVAudioPCMBuffer *buffer) {
        [lock lock];
        if (!began) began = now() + 2.7;
        // AVPlayer warms up with silence, which speakers play as well.
        if (silence < 0 && LWLoudest(buffer) > 0.01f) silence = seconds;
        seconds += buffer.frameLength / buffer.format.sampleRate;
        [lock unlock];
    };
    [self.stream play];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 20.5); }];
    for (NSUInteger i = 0; i < 20; i++) {
        [self settle:0.05];
        [lock lock];
        NSTimeInterval heard = 20 + now() - began - silence;
        [lock unlock];
        XCTAssertEqualWithAccuracy(self.stream.position, heard, 0.015);
    }
}

- (void)testWithSpeakersNeitherAPauseNorAJumpMovesThePositionBack {
    [self serve:60];
    [self playFrom:20 address:@"https://example.com/a.mp3"];
    self.stream.speakerLatency = ^{ return 2.0; };
    [self waitUntil:^{ return (BOOL)(self.stream.position > 20.3); }];
    [self.stream pause];
    NSTimeInterval held = self.stream.position;
    [self settle:0.3];
    XCTAssertEqualWithAccuracy(self.stream.position, held, 0.001);
    for (NSUInteger i = 0; i < 2; i++) {
        [self.stream play];
        [self waitFor:LWAudioStreamStatusPlaying];
        [self settle:0.3];
        [self.stream pause];
        [self settle:0.2];
        XCTAssertEqualWithAccuracy(self.stream.position, held, 0.001, @"nothing more was heard");
    }
    [self.stream jumpTo:45];
    [self settle:0.3];
    XCTAssertEqual(self.stream.position, 45);
    [self.stream play];
    [self waitFor:LWAudioStreamStatusPlaying];
    [self settle:0.3];
    XCTAssertEqual(self.stream.position, 45);
}

- (void)testWithSpeakersAPauseAtTheEndStaysTheEnd {
    [self serve:20];
    __block NSUInteger ends = 0;
    [self playFrom:19.5 address:@"https://example.com/a.mp3"];
    self.stream.speakerLatency = ^{ return 1.0; };
    self.stream.finishedHandler = ^{ ends++; };
    [self waitUntil:^{ return (BOOL)(ends > 0); }];
    [self.stream pause];
    [self settle:0.3];
    XCTAssertEqualWithAccuracy(self.stream.position, 20, 0.01);
}

/// Speakers play their last half second only when more audio follows it. AVPlayer goes on with silence behind the end, which pushes it out.
- (void)testSilenceFollowsTheEndForTheSpeakers {
    [self serve:20];
    for (NSNumber *start in @[@17, @19.8]) {
        __block NSUInteger ends = 0;
        __block double seconds = 0, silence = 0;
        [self playFrom:start.doubleValue address:@"https://example.com/a.mp3"];
        self.stream.speakerLatency = ^{ return 2.5; };
        self.stream.finishedHandler = ^{ ends++; };
        self.stream.audioHandler = ^(AVAudioPCMBuffer *buffer) {
            @synchronized (self) {
                double length = buffer.frameLength / buffer.format.sampleRate;
                BOOL sounds = LWLoudest(buffer) > 0.01f;
                if (sounds) seconds += length;
                silence = sounds ? 0 : silence + length;
            }
        };
        [self waitUntil:^{ return (BOOL)(ends > 0); }];
        @synchronized (self) {
            XCTAssertGreaterThan(seconds, 20 - start.doubleValue - 0.15, @"The end itself is handed out whole");
            XCTAssertGreaterThan(silence, 1, @"Twice of what a group needs");
        }
        [self.stream stop];
    }
}

- (void)testALengthThatIsOnlyGuessedNeitherEndsNorHidesTheRest {
    [self serveFile:[LWTestAudio silenceOf:12 falling:YES told:NO]];
    __block NSUInteger ends = 0;
    [self playFrom:6 address:@"https://example.com/a.mp3"];
    self.stream.finishedHandler = ^{ ends++; };
    [self waitFor:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.stream.length, 0);
    XCTAssertEqualWithAccuracy(self.stream.guessedLength, 7.5, 0.5);
    [self waitUntil:^{ return (BOOL)(self.stream.position > 8.5); }];
    XCTAssertEqual(ends, 0);

    [self.stream jumpTo:11];
    XCTAssertEqual(self.stream.position, 11);
    [self waitUntil:^{ return (BOOL)(self.stream.position > 11.2); }];
    XCTAssertEqual(ends, 0);
    XCTAssertEqualWithAccuracy(self.stream.length, 12, 0.1, @"now the whole file was read");
    [self waitUntil:^{ return (BOOL)(ends > 0); }];
    XCTAssertEqualWithAccuracy(self.stream.position, 12, 0.1);
}

- (void)testAPlaceBehindTheGuessedLengthIsReachedAtOnceAndWhilePaused {
    [self serveFile:[LWTestAudio silenceOf:60 falling:YES told:NO]];
    __block NSUInteger ends = 0;
    [self playFrom:50 address:@"https://example.com/a.mp3"];
    self.stream.finishedHandler = ^{ ends++; };
    [self waitUntil:^{ return (BOOL)(self.stream.position > 50.2); }];
    XCTAssertEqualWithAccuracy(self.stream.length, 60, 0.1);
    [self.stream stop];

    [self playFrom:3 address:@"https://example.com/a.mp3"];
    self.stream.finishedHandler = ^{ ends++; };
    [self waitUntil:^{ return (BOOL)(self.stream.position > 3.2); }];
    [self.stream pause];
    [self.stream jumpTo:55];
    [self settle:0.3];
    XCTAssertEqual(self.stream.position, 55);
    XCTAssertEqual(self.stream.status, LWAudioStreamStatusIdle);
    [self.stream play];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 55.2); }];
    XCTAssertEqual(ends, 0);
}

- (void)testAVBRIHeaderTellsTheLengthToo {
    NSMutableData *file = [[LWTestAudio silenceOf:60 falling:YES told:YES] mutableCopy];
    uint32_t frames = 60 * 44100 / 1152, size = (uint32_t)file.length;
    // Version, delay and quality, then size and frames, then a table with a single entry of four bytes for all frames.
    uint16_t about[] = {CFSwapInt16HostToBig(1), 0, CFSwapInt16HostToBig(75)};
    uint32_t amounts[] = {CFSwapInt32HostToBig(size), CFSwapInt32HostToBig(frames)};
    uint16_t table[] = {CFSwapInt16HostToBig(1), CFSwapInt16HostToBig(1), CFSwapInt16HostToBig(4), CFSwapInt16HostToBig((uint16_t)frames)};
    uint32_t entry = CFSwapInt32HostToBig(size);
    NSMutableData *header = [NSMutableData dataWithBytes:"VBRI" length:4];
    [header appendBytes:about length:sizeof(about)];
    [header appendBytes:amounts length:sizeof(amounts)];
    [header appendBytes:table length:sizeof(table)];
    [header appendBytes:&entry length:sizeof(entry)];
    [file resetBytesInRange:NSMakeRange(4, 32)];
    [file replaceBytesInRange:NSMakeRange(36, header.length) withBytes:header.bytes];
    [self serveFile:file];
    [self playFrom:3 address:@"https://example.com/a.mp3"];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 3.2); }];
    XCTAssertEqual(self.stream.guessedLength, 0);
    XCTAssertEqualWithAccuracy(self.stream.length, 60, 0.2);
}

/// How often the file was wanted from its start to its end.
- (NSUInteger)wholeRequests {
    NSUInteger count = 0;
    for (NSURLRequest *request in LWTestServer.requests) count += [[request valueForHTTPHeaderField:@"Range"] isEqualToString:@"bytes=0-"];
    return count;
}

- (void)testPausingWhileTheWholeFileIsReadLoadsItOnlyOnce {
    NSData *file = [LWTestAudio silenceOf:60 falling:YES told:NO];
    for (NSNumber *latency in @[@0, @2]) {
        LWTestServer.handler = ^(NSURLRequest *request) {
            LWTestAnswer *answer = [LWTestAudio answerWithFile:file forRequest:request];
            answer.delay = 0.5;
            return answer;
        };
        [self playFrom:3 address:@"https://example.com/a.mp3"];
        if (latency.doubleValue > 0) self.stream.speakerLatency = ^{ return latency.doubleValue; };
        [self waitUntil:^{ return (BOOL)(self.stream.position > 3.2); }];
        NSUInteger before = self.wholeRequests;
        [self.reported removeAllObjects];
        [self.stream jumpTo:50];
        __weak id opened = [self.stream valueForKey:@"file"];
        XCTAssertNotNil(opened);
        for (NSUInteger i = 0; i < 4; i++) {
            [self.stream pause];
            XCTAssertEqual(self.stream.status, LWAudioStreamStatusIdle);
            [self settle:0.05];
            [self.stream play];
            XCTAssertEqual(self.stream.status, LWAudioStreamStatusBuffering);
            [self settle:0.05];
        }
        XCTAssertEqual([self.stream valueForKey:@"file"], opened, @"the same file goes on");
        [self waitUntil:^{ return (BOOL)(self.stream.position > 50.2); }];
        XCTAssertEqual(self.stream.status, LWAudioStreamStatusPlaying);
        XCTAssertLessThanOrEqual(self.wholeRequests - before, 1U);
        XCTAssertFalse([self.reported containsObject:@(LWAudioStreamStatusFailed)]);
        XCTAssertNil(self.error);
        [self.stream stop];
    }
}

- (void)testAPauseWhileOpeningHoldsUntilItIsPlayedAgain {
    NSData *file = [LWTestAudio toneOf:60];
    LWTestServer.handler = ^(NSURLRequest *request) {
        LWTestAnswer *answer = [LWTestAudio answerWithFile:file forRequest:request];
        answer.delay = 0.2;
        return answer;
    };
    [self playFrom:20 address:@"https://example.com/a.mp3"];
    [self.stream pause];
    [self settle:1.5];
    XCTAssertEqual(self.stream.position, 20);
    XCTAssertEqual(self.stream.status, LWAudioStreamStatusIdle);
    [self.stream play];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 20.2); }];
    XCTAssertEqual(self.stream.status, LWAudioStreamStatusPlaying);
}

- (void)testAStopWhileAnAnswerIsDueLeavesNothingBehind {
    NSData *file = [LWTestAudio silenceOf:60 falling:YES told:NO];
    LWTestServer.handler = ^(NSURLRequest *request) {
        LWTestAnswer *answer = [LWTestAudio answerWithFile:file forRequest:request];
        answer.delay = 30;
        return answer;
    };
    __weak LWAudioFile *opened;
    __weak AVAsset *asset;
    @autoreleasepool {
        [self playFrom:0 address:@"https://example.com/a.mp3"];
        opened = [self.stream valueForKey:@"file"];
        asset = opened.asset;
        XCTAssertNotNil(asset);
        [self waitUntil:^{ return (BOOL)(LWTestServer.requests.count > 0); }];
        [self.stream stop];
    }
    [self waitUntil:^{ return (BOOL)(!opened && !asset); }];
    XCTAssertFalse([self.reported containsObject:@(LWAudioStreamStatusFailed)]);
    XCTAssertNil(self.error);
}

- (void)testTheEndTellsTheLengthAndAHeaderDoesFromTheStart {
    [self serveFile:[LWTestAudio silenceOf:12 falling:NO told:NO]];
    __block NSUInteger ends = 0;
    [self playFrom:9 address:@"https://example.com/a.mp3"];
    self.stream.finishedHandler = ^{ ends++; };
    [self waitFor:LWAudioStreamStatusPlaying];
    XCTAssertEqual(self.stream.length, 0);
    XCTAssertGreaterThan(self.stream.guessedLength, 15);
    [self waitUntil:^{ return (BOOL)(ends > 0); }];
    XCTAssertEqualWithAccuracy(self.stream.length, 12, 0.2);
    XCTAssertEqual(self.stream.position, self.stream.length);
    [self.stream stop];

    // A cover stands before the sound and is longer than what arrives at first.
    NSMutableData *file = [NSMutableData dataWithBytes:(uint8_t[]){'I', 'D', '3', 4, 0, 0, 0, 0x0C, 0, 0} length:10];
    [file increaseLengthBy:0x0C << 14];
    [file appendData:[LWTestAudio silenceOf:60 falling:YES told:YES]];
    [self serveFile:file];
    [self playFrom:50 address:@"https://example.com/b.mp3"];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 50.2); }];
    XCTAssertEqualWithAccuracy(self.stream.length, 60, 0.2);
}

- (void)testTheEndIsReportedOnceAndAnotherJumpPlaysOn {
    [self serve:20];
    __block NSUInteger ends = 0;
    [self playFrom:19.5 address:@"https://example.com/a.mp3"];
    self.stream.finishedHandler = ^{ ends++; };
    [self waitUntil:^{ return (BOOL)(ends > 0); }];
    XCTAssertEqualWithAccuracy(self.stream.position, 20, 0.1);
    [self.stream jumpTo:3];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 3.2); }];
    XCTAssertEqual(ends, 1);
}

- (void)testSamplesAndBarsArriveAlthoughNothingIsHeard {
    [self serve:20];
    __block AVAudioFrameCount frames = 0;
    __block NSUInteger bars = 0;
    __block float loudest = 0;
    [self playFrom:0 address:@"https://example.com/a.mp3"];
    self.stream.localOutputSilenced = YES;
    self.stream.audioHandler = ^(AVAudioPCMBuffer *buffer) {
        @synchronized (self) {
            frames += buffer.frameLength;
            for (AVAudioFrameCount i = 0; i < buffer.frameLength; i++) loudest = MAX(loudest, buffer.floatChannelData[0][i]);
        }
    };
    self.stream.spectrumHandler = ^(NSArray<NSNumber *> *bands) { bars++; };
    [self waitUntil:^{ @synchronized (self) { return (BOOL)(frames > 8000 && bars > 2); } }];
    @synchronized (self) { XCTAssertEqualWithAccuracy(loudest, 8000 / 32768.0, 0.05); }
}

- (void)testAMissingFileAndALocalAddressFail {
    LWTestServer.handler = ^(NSURLRequest *request) { return [LWTestAnswer answerWithStatus:404 headers:nil body:@"none"]; };
    [self playFrom:12 address:@"https://example.com/a.mp3"];
    [self waitFor:LWAudioStreamStatusFailed];
    [self waitUntil:^{ return (BOOL)(self.error != nil); }];
    XCTAssertEqualObjects(self.error.domain, LWFeedErrorDomain);
    XCTAssertEqual(self.stream.position, 12);

    [self playFrom:0 address:@"http://127.0.0.1/a.mp3"];
    self.error = nil;
    [self waitUntil:^{ return (BOOL)(self.error != nil); }];
    XCTAssertEqual(self.error.code, LWFeedErrorForbiddenAddress);
}

- (void)testAServerThatKnowsNoPartsPlaysToo {
    NSData *file = [LWTestAudio toneOf:20];
    LWTestServer.handler = ^(NSURLRequest *request) {
        LWTestAnswer *answer = [LWTestAnswer answerWithStatus:200 headers:@{@"Content-Length": @(file.length).stringValue} body:nil];
        answer.body = file;
        return answer;
    };
    [self playFrom:0 address:@"https://example.com/a.mp3"];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 0.2); }];
}

- (void)testARedirectIsFollowedOnlyOnce {
    NSData *file = [LWTestAudio toneOf:60];
    LWTestServer.handler = ^LWTestAnswer *(NSURLRequest *request) {
        if ([request.URL.path isEqualToString:@"/count"]) return [LWTestAnswer answerWithStatus:302 headers:@{@"Location": @"https://example.org/a.mp3"} body:nil];
        return [LWTestAudio answerWithFile:file forRequest:request];
    };
    [self playFrom:40 address:@"https://example.com/count"];
    [self waitUntil:^{ return (BOOL)(self.stream.position > 40.2); }];
    NSArray *counted = [LWTestServer.requests filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"URL.path == '/count'"]];
    XCTAssertEqual(counted.count, 1);
}

- (void)testTheFirstBytesTellTheKind {
    NSString *(^kind)(NSString *, NSString *, NSString *) = ^(NSString *start, NSString *type, NSString *address) {
        return [LWAudioFile kindOfFileWithStart:[start dataUsingEncoding:NSISOLatin1StringEncoding] mediaType:type address:[NSURL URLWithString:address]];
    };
    XCTAssertEqualObjects(kind(@"ID3", @"text/html", @"https://example.com/a"), @"public.mp3");
    XCTAssertEqualObjects(kind(@"\u00FF\u00FBd", @"audio/mp4", @"https://example.com/a.m4a"), @"public.mp3");
    XCTAssertEqualObjects(kind(@"\u00FF\u00F1P", @"audio/mpeg", @"https://example.com/a.aac"), @"public.aac-audio");
    XCTAssertEqualObjects(kind(@"\0\0\0 ftypM4A ", @"audio/mpeg", @"https://example.com/a.mp3"), @"com.apple.m4a-audio");
    XCTAssertEqualObjects(kind(@"\0\0\0 ftypisom", @"video/mp4", @"https://example.com/a"), @"public.mpeg-4");
}

/// The time from the request to the first sound, without the way through the network. It writes `episodes-start.txt` into the temporary folder.
- (void)testAnEpisodeStartsAtOnce {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_MEASURES"], @"Only on request");

    [self serve:3600];
    NSMutableString *notes = NSMutableString.new;
    for (NSNumber *position in @[@0, @1800, @3000]) {
        NSDate *start = NSDate.date;
        [self playFrom:position.doubleValue address:@"https://example.com/long.mp3"];
        [self waitFor:LWAudioStreamStatusPlaying];
        NSTimeInterval time = -start.timeIntervalSinceNow;
        [notes appendFormat:@"start at %@ s: %.0f ms\n", position, time * 1000];
        XCTAssertLessThan(time, 1);
        [self.stream stop];
    }
    NSURL *file = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"episodes-start.txt"];
    [notes writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

@end
