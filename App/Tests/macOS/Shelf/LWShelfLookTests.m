//
//  LWShelfLookTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfStage.h"
#import "Macros.h"

/**
 Pictures of the shelf for the eye.

 They take a while and prove nothing by themselves, so they run only on request:

     TEST_RUNNER_SHELF_PICTURES=1 Scripts/run-tests.sh LWShelfLookTests
 */
@interface LWShelfLookTests : XCTestCase
@end

@implementation LWShelfLookTests

- (void)setUp {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");
}

- (void)testEverySizeAndNumberInBothAppearances {
    let sizes = @[@[@1080, @680], @[@1480, @900], @[@2200, @1300]];
    for (NSArray<NSNumber *> *size in sizes) for (NSNumber *count in @[@0, @3, @20, @200]) for (NSNumber *isDark in @[@NO, @YES]) {
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue)
                                         subscriptions:count.unsignedIntegerValue dark:isDark.boolValue];
        [stage keep:[NSString stringWithFormat:@"%@-%@-%@", size[0], count, isDark.boolValue ? @"dark" : @"light"]];
        [stage close];
    }
}

/// The books at rest, with one on air and with one open.
- (void)testFewAndManyBooks {
    for (NSArray<NSNumber *> *size in @[@[@1080, @680], @[@1480, @900]]) for (NSNumber *isDark in @[@NO, @YES]) for (NSNumber *count in @[@2, @5, @9, @14, @20, @40]) {
        let example = [LWShelfExample exampleWithSubscriptions:count.unsignedIntegerValue];
        for (LWShelfPodcast *podcast in example.podcasts) podcast.broadcast = LWShelfBroadcastNone;
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue) example:example dark:isDark.boolValue];
        NSString *name = [NSString stringWithFormat:@"%@-%@-%02d", size[0], isDark.boolValue ? @"dark" : @"light", count.intValue];
        [stage keep:[name stringByAppendingString:@"-quiet"]];
        let live = stage.shelf.state.books[stage.shelf.state.books.count / 2];
        live.broadcast = LWShelfBroadcastLive;
        live.liveSince = [NSDate dateWithTimeIntervalSinceNow:-72 * 60];
        [example announceChange];
        [stage wait:1.8];
        [stage keep:[name stringByAppendingString:@"-live"]];
        [stage.shelf toggleBook:stage.shelf.state.books[1].identifier];
        [stage wait:2];
        [stage keep:[name stringByAppendingString:@"-open"]];
        [stage close];
    }
}

- (void)testAScrolledRow {
    for (NSNumber *isDark in @[@NO, @YES]) {
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1080, 680) subscriptions:20 dark:isDark.boolValue];
        [stage.row showBook:stage.bookSpines[17].podcast.identifier animated:NO];
        [stage wait:0.5];
        [stage keep:[NSString stringWithFormat:@"scrolled-%@", isDark.boolValue ? @"dark" : @"light"]];
        [stage close];
    }
}

- (void)testEverySheet {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:16 dark:NO];
    for (LWShelfPage page = LWShelfPageToday; page <= LWShelfPageSearch; page++) {
        [stage.shelf togglePage:page];
        [stage wait:1];
        [stage keep:[NSString stringWithFormat:@"sheet-%ld", page]];
    }
    [stage close];
}

- (void)testABookOnItsWay {
    for (NSNumber *isDark in @[@NO, @YES]) {
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:16 dark:isDark.boolValue];
        [stage.shelf toggleBook:@"p1"];
        for (NSUInteger i = 0; i < 6; i++) {
            [stage wait:i == 5 ? 0.6 : 0.13];
            [stage keep:[NSString stringWithFormat:@"book-%@-%lu", isDark.boolValue ? @"dark" : @"light", i]];
        }
        [stage close];
    }
}

- (void)testABookBelowThePointer {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:9 dark:NO];
    [[stage spineOf:@"p7"].spine pointerIsOver:YES down:NO];
    [stage wait:0.4];
    [stage keep:@"hover"];
    [stage close];
}

- (void)testTheChoiceOfADigit {
    for (NSArray<NSNumber *> *size in @[@[@1080, @680], @[@1480, @900]]) for (NSNumber *isDark in @[@NO, @YES]) {
        let example = [LWShelfExample exampleWithSubscriptions:12];
        example.providesPages = YES;
        example.podcasts[1].pinned = YES;
        example.digits[@4] = @"p1";
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue) example:example dark:isDark.boolValue];
        [stage.shelf toggleBook:@"p1"];
        [stage wait:1.5];
        NSString *name = [NSString stringWithFormat:@"digit-%@-%@", size[0], isDark.boolValue ? @"dark" : @"light"];
        [stage keep:name];
        [stage.booksOutside.firstObject.hotspots[3] accessibilityPerformPress];
        [stage wait:0.8];
        [stage keep:[name stringByAppendingString:@"-choice"]];
        [stage close];
    }
}

@end
