//
//  LWSpeakerDelayTests.m
//  How long this Mac waits for speakers, calculated from known times.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWDelayLine.h"
#import "LWSpeakerDelay.h"

@interface LWSpeakerDelayTests : XCTestCase
@end

@implementation LWSpeakerDelayTests

/// Notes the same reading for this many tenths of a second.
static BOOL LWNote(LWSpeakerDelay *delay, NSTimeInterval reading, NSUInteger tenths) {
    BOOL changed = NO;
    for (NSUInteger i = 0; i < tenths; i++) changed |= [delay noteReading:reading lasting:0.1];
    return changed;
}

- (void)testTheFirstReadingReplacesTheGuessAtOnce {
    LWSpeakerDelay *delay = LWSpeakerDelay.new;
    XCTAssertEqual(delay.seconds, 2.5);
    XCTAssertFalse([delay noteReading:NAN lasting:0.1], @"the group cannot tell yet");
    XCTAssertEqual(delay.seconds, 2.5);
    XCTAssertTrue([delay noteReading:2.68 lasting:0.1]);
    XCTAssertEqual(delay.seconds, 2.68);
}

- (void)testSmallFluctuationsAndSingleOutliersChangeNothing {
    LWSpeakerDelay *delay = LWSpeakerDelay.new;
    LWNote(delay, 2.6, 1);
    for (NSUInteger i = 0; i < 100; i++) {
        NSTimeInterval reading = i % 5 == 3 ? 0.4 : 2.6 + (i % 2 ? 0.004 : -0.004);
        XCTAssertFalse([delay noteReading:reading lasting:0.1]);
    }
    XCTAssertEqual(delay.seconds, 2.6);
}

- (void)testALastingChangeIsFollowedWithinASecond {
    LWSpeakerDelay *delay = LWSpeakerDelay.new;
    LWNote(delay, 2.6, 3);
    XCTAssertTrue(LWNote(delay, 3.1, 10));
    XCTAssertEqualWithAccuracy(delay.seconds, 3.1, 0.0001);
}

- (void)testASlowDriftNeverLeavesTheTolerance {
    LWSpeakerDelay *delay = LWSpeakerDelay.new;
    // A clock that is off by 100 parts per million, for ten minutes.
    for (NSUInteger i = 0; i < 6000; i++) {
        NSTimeInterval reading = 2.6 + i * 0.1 * 0.0001;
        [delay noteReading:reading lasting:0.1];
        XCTAssertEqualWithAccuracy(delay.seconds, reading, 0.0052);
    }
}

- (void)testAReadingStaysWithinWhatTheLineCanHold {
    LWSpeakerDelay *delay = LWSpeakerDelay.new;
    LWNote(delay, 40, 1);
    XCTAssertEqual(delay.seconds, LWDelayLine.longestDelay);
    LWNote(delay, -1, 10);
    XCTAssertEqual(delay.seconds, 0);
}

// MARK: - The line

static const double kRate = 48000;

- (LWDelayLine *)line {
    LWDelayLine *line = LWDelayLine.new;
    [line prepareForRate:kRate channels:2];
    return line;
}

/// Sends this many seconds of a tone through the line. The second channel is the first upside down.
- (NSData *)playSeconds:(NSTimeInterval)seconds from:(NSUInteger)start through:(LWDelayLine *)line {
    NSUInteger count = (NSUInteger)(seconds * kRate);
    NSMutableData *left = [NSMutableData dataWithLength:count * sizeof(float)], *right = left.mutableCopy;
    float *l = left.mutableBytes, *r = right.mutableBytes;
    for (NSUInteger i = 0; i < count; i++) {
        l[i] = 0.5f * (float)sin(2 * M_PI * 220 * (double)(start + i) / kRate);
        r[i] = -l[i];
    }
    for (NSUInteger at = 0; at < count; at += 512) {
        float *samples[] = {l + at, r + at};
        [line process:samples frames:MIN(512, count - at)];
    }
    for (NSUInteger i = 0; i < count; i++) if (l[i] != -r[i]) { XCTFail(@"the channels drift apart"); break; }
    return left;
}

/// How much the loudest step between two samples exceeds that of the tone itself.
- (float)roughnessOf:(NSData *)sound {
    const float *samples = sound.bytes;
    float most = 0;
    for (NSUInteger i = 1; i < sound.length / sizeof(float); i++) most = MAX(most, fabsf(samples[i] - samples[i - 1]));
    return most / (0.5f * (float)(2 * M_PI * 220 / kRate));
}

/// The delay of the tone at the end of the sound, within one of its periods of 4.5 ms.
- (BOOL)sound:(NSData *)sound endsLike:(NSTimeInterval)delay at:(NSUInteger)end {
    const float *samples = sound.bytes;
    NSUInteger count = sound.length / sizeof(float);
    for (NSUInteger i = 1; i <= 1000; i++) {
        double expected = 0.5 * sin(2 * M_PI * 220 * ((double)(end - i) / kRate - delay));
        if (fabs(samples[count - i] - expected) > 0.001) return NO;
    }
    return YES;
}

- (void)testItHoldsBackMoreThanFourSecondsToTheSample {
    for (NSNumber *seconds in @[@0, @0.5, @2.68, @4.2, @5.9]) {
        LWDelayLine *line = self.line;
        line.delay = seconds.doubleValue;
        NSData *sound = [self playSeconds:7 from:0 through:line];
        const float *samples = sound.bytes;
        NSUInteger late = (NSUInteger)lround(seconds.doubleValue * kRate);
        for (NSUInteger i = 0; i < sound.length / sizeof(float); i++) {
            float expected = i < late ? 0 : 0.5f * (float)sin(2 * M_PI * 220 * (double)(i - late) / kRate);
            if (samples[i] != expected) { XCTFail(@"%@ s: frame %lu", seconds, i); break; }
        }
    }
}

- (void)testASmallCorrectionGlidesWithoutAnyStep {
    LWDelayLine *line = self.line;
    line.delay = 1;
    [self playSeconds:2 from:0 through:line];
    line.delay = 1.01;
    NSData *sound = [self playSeconds:4 from:(NSUInteger)(2 * kRate) through:line];
    XCTAssertLessThan([self roughnessOf:sound], 1.01, @"no louder step than in the tone itself");
    XCTAssertTrue([self sound:sound endsLike:1.01 at:(NSUInteger)(6 * kRate)]);
}

- (void)testALargeCorrectionCrossfades {
    LWDelayLine *line = self.line;
    line.delay = 1;
    [self playSeconds:2 from:0 through:line];
    // Half a period on top, so a cut would be as loud as it gets.
    NSTimeInterval target = 1.6 + 0.5 / 220;
    line.delay = target;
    NSData *sound = [self playSeconds:0.2 from:(NSUInteger)(2 * kRate) through:line];
    XCTAssertLessThan([self roughnessOf:sound], 1.2);
    NSTimeInterval rounded = round(target * kRate) / kRate;
    XCTAssertTrue([self sound:sound endsLike:rounded at:(NSUInteger)(2.2 * kRate)]);
}

@end
