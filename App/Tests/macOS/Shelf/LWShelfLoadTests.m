//
//  LWShelfLoadTests.m
//  How much work the shelf causes whilst nobody touches it and whilst a book comes out.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <QuartzCore/QuartzCore.h>
#import <sys/resource.h>
#import "LWShelfStage.h"
#import "Macros.h"
#import "XCTestCase+Playable.h"

/// Runs only with SHELF_MEASURES, because it takes its time and needs a quiet Mac.
@interface LWShelfLoadTests : XCTestCase
@end

@implementation LWShelfLoadTests

- (BOOL)setUpWithError:(NSError **)error {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_MEASURES"]);
    return YES;
}

/// Adds a line to `Shelf/load.txt` in the temporary folder of the test host.
- (void)note:(NSString *)line {
    let folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Shelf"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    let path = [folder stringByAppendingPathComponent:@"load.txt"];
    NSString *known = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] ?: @"";
    [[known stringByAppendingFormat:@"%@\n", line] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

/// Processor seconds this process has used so far, on all threads.
static double usedSeconds(void) {
    struct rusage usage;
    getrusage(RUSAGE_SELF, &usage);
    return usage.ru_utime.tv_sec + usage.ru_stime.tv_sec + (usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6;
}

- (void)testAnUntouchedShelfNeedsAtMostOnePercent {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:20 dark:NO];
    [stage wait:3];
    for (NSNumber *isWatched in @[@YES, @NO]) {
        stage.watched = isWatched.boolValue;
        [stage wait:1];
        let used = usedSeconds();
        let start = CACurrentMediaTime();
        // Until past the minute, so the notes of three live books are painted once.
        [stage wait:61];
        let percent = 100 * (usedSeconds() - used) / (CACurrentMediaTime() - start);
        [self note:[NSString stringWithFormat:@"idle, watched %@: %.3f %%", isWatched, percent]];
        XCTAssertLessThan(percent, 1);
    }
    [stage close];
}

- (void)testNothingHoldsUpAMovingBook {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:20 dark:NO];
    [stage wait:2];
    for (NSString *identifier in @[@"p5", @"p5", @"p1", @"p12", @"p12"]) {
        let used = usedSeconds();
        let start = CACurrentMediaTime();
        [stage.shelf toggleBook:identifier];
        let call = CACurrentMediaTime() - start;
        // The longest time the main thread was not free, and how often it missed a frame of 60 per second.
        __block CFTimeInterval last = CACurrentMediaTime(), longest = 0;
        __block NSUInteger missed = 0;
        let timer = [NSTimer scheduledTimerWithTimeInterval:0.002 repeats:YES block:^(NSTimer *timer) {
            let now = CACurrentMediaTime();
            longest = MAX(longest, now - last);
            if (now - last > 1.0 / 60) missed++;
            last = now;
        }];
        [stage wait:1.5];
        [timer invalidate];
        [self note:[NSString stringWithFormat:@"motion %@: call %.1f ms, longest hold %.1f ms, holds over a frame %lu, processor %.0f ms", identifier,
              call * 1000, longest * 1000, missed, (usedSeconds() - used) * 1000]];
        XCTAssertLessThan(call, [self timeLimit:0.1]);
        XCTAssertLessThan(longest, [self timeLimit:0.05]);
    }
    [stage close];
}

@end
