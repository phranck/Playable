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
- (void)serve:(NSTimeInterval)seconds {
    NSData *file = [LWTestAudio toneOf:seconds];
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
    self.stream.latency = 2;
    [self waitFor:LWAudioStreamStatusPlaying];
    [self waitUntil:^{ return (BOOL)(self.stream.position < 20); }];
    [self.stream pause];
    XCTAssertEqualWithAccuracy(self.stream.position, 18.1, 0.5);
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
