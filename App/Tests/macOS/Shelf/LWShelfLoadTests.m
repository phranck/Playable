//
//  LWShelfLoadTests.m
//  How much work the shelf causes whilst nobody touches it and whilst a book comes out.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>
#import <sys/resource.h>
#import "LWAirPlaySpeakerSearch.h"
#import "LWChoiceControl.h"
#import "LWPodcastGrid.h"
#import "LWShelfInterface.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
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

/// The memory Activity Monitor shows for this process, in megabytes.
static double usedMegabytes(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count);
    return info.phys_footprint / 1e6;
}

/// The whole interface with stored data, from nothing to the first picture. Run it alone, so nothing is prepared yet.
- (void)testTheInterfaceIsThereAtOnceAndStaysSmall {
    let example = [LWShelfExample exampleWithSubscriptions:20 others:480];
    let menu = NSApp.mainMenu;
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    let before = usedMegabytes();

    let start = CACurrentMediaTime();
    let transport = LWQuietPlayer.new;
    let player = [[LWShelfPlayer alloc] initWithPlayer:transport clock:^{ return CACurrentMediaTime(); }];
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:1 browserFactory:^{ return LWQuietBrowser.new; }];
    let sound = [[LWShelfSound alloc] initWithPlayer:transport search:search defaults:defaults];
    let settings = [[LWShelfSettings alloc] initWithDefaults:defaults system:LWSettingsSystem.new users:LWUserManager.sharedManager];
    LWShelfWindow *window = [[NSClassFromString(@"LWShelfStageWindow") alloc] initWithShelf:NSView.new autosaveName:@""];
    window.animationBehavior = NSWindowAnimationBehaviorNone;
    [window setValue:@YES forKey:@"pretendsToBeWatched"];
    [window setFrame:NSMakeRect(-9000, 0, 1480, 900) display:NO];
    let interface = [[LWShelfInterface alloc] initWithWindow:window source:example settings:settings player:player sound:sound defaults:defaults];
    [interface show:nil];
    [window displayIfNeeded];
    [CATransaction flush];
    let duration = CACurrentMediaTime() - start;

    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:5]];
    let used = usedSeconds(), rest = CACurrentMediaTime();
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:61]];
    let percent = 100 * (usedSeconds() - used) / (CACurrentMediaTime() - rest);
    let after = usedMegabytes();
    [self note:[NSString stringWithFormat:@"interface: first picture %.0f ms, memory %.0f MB (test host alone %.0f MB), idle %.3f %%",
                duration * 1000, after, before, percent]];
    XCTAssertLessThan(duration, 0.5);
    XCTAssertLessThan(after, 200);
    XCTAssertLessThan(percent, 1);

    [window orderOut:nil];
    [window close];
    NSApp.mainMenu = menu;
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:self.className];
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

/// Scrolls through 500 podcasts, first when every cell is new and then when all of them exist.
- (void)testBrowseScrollsWithinAFrame {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:[LWShelfExample exampleWithSubscriptions:20 others:480] dark:NO];
    [stage.shelf togglePage:LWShelfPageBrowse];
    [stage wait:2];
    for (NSString *view in @[@"list", @"grid"]) {
        LWChoiceControl *views = [stage viewsOfClass:LWChoiceControl.class in:stage.sheet].lastObject;
        let start = CACurrentMediaTime();
        views.choose([view isEqualToString:@"grid"]);
        [stage.window displayIfNeeded];
        [CATransaction flush];
        let duration = CACurrentMediaTime() - start;
        [stage wait:1];

        LWPodcastGrid *grid = [stage viewsOfClass:LWPodcastGrid.class in:stage.sheet].firstObject;
        let end = NSHeight(grid.documentView.frame) - NSHeight(grid.contentView.bounds);
        for (NSString *pass in @[@"first", @"second"]) {
            let steps = [NSMutableArray<NSNumber *> new];
            // 60 points per frame are 3600 or more per second, a fast throw.
            for (CGFloat top = 0; top < end; top += 60) {
                let step = CACurrentMediaTime();
                [grid.contentView scrollToPoint:NSMakePoint(0, top)];
                [grid reflectScrolledClipView:grid.contentView];
                [stage.window displayIfNeeded];
                [CATransaction flush];
                [steps addObject:@(1000 * (CACurrentMediaTime() - step))];
                [stage wait:0.004];
            }
            [steps sortUsingSelector:@selector(compare:)];
            let late = [steps filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"self > %f", 1000.0 / 120]].count;
            [self note:[NSString stringWithFormat:@"browse %@, %@ pass: switch %.1f ms, %lu frames, median %.2f ms, 99 %% below %.2f ms, longest %.2f ms, over 8.3 ms %lu",
                  view, pass, duration * 1000, steps.count, steps[steps.count / 2].doubleValue, steps[steps.count * 99 / 100].doubleValue, steps.lastObject.doubleValue, late]];
            XCTAssertLessThan(steps[steps.count * 99 / 100].doubleValue, 1000.0 / 60);
        }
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

/// Leaning, straightening, coming, leaving and going on air, whilst the main thread is watched.
- (void)testNothingHoldsUpAMovingRow {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:14 dark:NO];
    [stage wait:2];
    let podcast = ^(NSString *identifier) {
        for (LWShelfPodcast *each in stage.example.podcasts) if ([each.identifier isEqualToString:identifier]) return each;
        return (LWShelfPodcast *)nil;
    };
    let leaning = [stage.bookSpines filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"frameCenterRotation != 0"]].firstObject.podcast.identifier;
    NSArray<NSArray *> *steps = @[
        @[@"leaning book out", ^{ [stage.shelf toggleBook:leaning]; }],
        @[@"leaning book home", ^{ [stage.shelf toggleBook:leaning]; }],
        @[@"on air", ^{ podcast(leaning).broadcast = LWShelfBroadcastLive; [stage.example announceChange]; }],
        @[@"leaves", ^{ podcast(@"p6").subscribed = NO; [stage.example announceChange]; }],
        @[@"comes", ^{ podcast(@"p6").subscribed = YES; [stage.example announceChange]; }],
        @[@"page", ^{ [stage.shelf togglePage:LWShelfPageToday]; }],
    ];
    for (NSArray *step in steps) {
        let used = usedSeconds();
        __block CFTimeInterval last = CACurrentMediaTime(), longest = 0;
        __block NSUInteger missed = 0;
        let timer = [NSTimer scheduledTimerWithTimeInterval:0.002 repeats:YES block:^(NSTimer *timer) {
            let now = CACurrentMediaTime();
            longest = MAX(longest, now - last);
            if (now - last > 1.0 / 60) missed++;
            last = now;
        }];
        ((dispatch_block_t)step[1])();
        [stage wait:2];
        [timer invalidate];
        [self note:[NSString stringWithFormat:@"row, %@: longest hold %.1f ms, holds over a frame %lu, processor %.0f ms", step[0], longest * 1000, missed, (usedSeconds() - used) * 1000]];
        XCTAssertLessThan(longest, 1.0 / 60);
    }
    [stage close];
}

- (void)testARowScrollsWithinAFrame {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1080, 680) subscriptions:20 dark:NO];
    [stage wait:2];
    let steps = [NSMutableArray<NSNumber *> new];
    for (NSUInteger i = 0; i < 400; i++) {
        let made = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, 0, i / 20 % 2 ? 12 : -12);
        let event = [NSEvent eventWithCGEvent:made];
        CFRelease(made);
        let start = CACurrentMediaTime();
        [stage.row scrollWheel:event];
        [stage.window displayIfNeeded];
        [CATransaction flush];
        [steps addObject:@(1000 * (CACurrentMediaTime() - start))];
        [stage wait:0.004];
    }
    [steps sortUsingSelector:@selector(compare:)];
    [self note:[NSString stringWithFormat:@"row scroll: median %.2f ms, 99 %% below %.2f ms, longest %.2f ms", steps[200].doubleValue, steps[396].doubleValue, steps.lastObject.doubleValue]];
    XCTAssertLessThan(steps[396].doubleValue, 1000.0 / 120);
    [stage close];
}

/// A hand carries a book through a full shelf from one end to the other and back, at 120 movements a second.
- (void)testABookIsCarriedWithinAFrame {
    for (NSNumber *width in @[@1920, @1080]) {
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(width.doubleValue, 900) subscriptions:20 dark:NO];
        stage.shelf.prefersNoMotion = NO;
        [stage wait:2];
        let book = stage.bookSpines[4];
        var point = [book convertPoint:NSMakePoint(NSMidX(book.bounds), NSMidY(book.bounds)) toView:nil];
        [stage send:NSEventTypeLeftMouseDown at:point];
        [stage wait:0.5];

        let steps = [NSMutableArray<NSNumber *> new];
        let orders = [NSMutableSet<NSArray *> new];
        __block CFTimeInterval last = CACurrentMediaTime(), longest = 0;
        let timer = [NSTimer scheduledTimerWithTimeInterval:0.001 repeats:YES block:^(NSTimer *timer) {
            let now = CACurrentMediaTime();
            longest = MAX(longest, now - last);
            last = now;
        }];
        let left = NSMinX(stage.row.room) + 10, right = NSMaxX(stage.row.room) - 10;
        let used = usedSeconds(), begin = CACurrentMediaTime();
        var way = 8.0;
        for (NSUInteger i = 0; i < 960; i++) {
            if (point.x + way > right || point.x + way < left) way = -way;
            point.x += way;
            let start = CACurrentMediaTime();
            [stage send:NSEventTypeLeftMouseDragged at:point];
            [stage.window displayIfNeeded];
            [CATransaction flush];
            [steps addObject:@(1000 * (CACurrentMediaTime() - start))];
            [orders addObject:[stage.shelf.state.books valueForKey:@"identifier"]];
            [stage wait:MAX(0.001, 1.0 / 120 - (CACurrentMediaTime() - start))];
        }
        let percent = 100 * (usedSeconds() - used) / (CACurrentMediaTime() - begin);
        [timer invalidate];
        [stage send:NSEventTypeLeftMouseUp at:point];
        [steps sortUsingSelector:@selector(compare:)];
        let late = [steps filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"self > %f", 1000.0 / 120]].count;
        [self note:[NSString stringWithFormat:@"carrying, %@ wide: %lu frames, %lu orders, median %.2f ms, 99 %% below %.2f ms, longest %.2f ms, over 8.3 ms %lu, longest hold %.1f ms, processor %.0f %%",
              width, steps.count, orders.count, steps[steps.count / 2].doubleValue, steps[steps.count * 99 / 100].doubleValue, steps.lastObject.doubleValue, late, longest * 1000, percent]];
        XCTAssertGreaterThan(orders.count, 10U);
        XCTAssertLessThan(steps[steps.count * 99 / 100].doubleValue, 1000.0 / 120);
        [stage wait:1];
        [stage close];
    }
}

/// Does something and watches the main thread meanwhile.
- (void)watch:(NSString *)name on:(LWShelfStage *)stage for:(NSTimeInterval)duration action:(void (^)(void))action {
    let used = usedSeconds();
    __block CFTimeInterval last = CACurrentMediaTime(), longest = 0;
    let timer = [NSTimer scheduledTimerWithTimeInterval:0.002 repeats:YES block:^(NSTimer *timer) {
        let now = CACurrentMediaTime();
        longest = MAX(longest, now - last);
        last = now;
    }];
    action();
    [stage wait:duration];
    [timer invalidate];
    [self note:[NSString stringWithFormat:@"1000 episodes, %@: longest hold %.1f ms, processor %.0f ms, memory %.0f MB", name,
                longest * 1000, (usedSeconds() - used) * 1000, usedMegabytes()]];
    XCTAssertLessThan(longest, 0.05, @"%@", name);
}

- (void)testAThousandEpisodesStayFluid {
    let example = [LWShelfExample exampleWithSubscriptions:20];
    [example addEpisodes:1000 toPodcast:@"p4"];
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:example dark:NO];
    [stage wait:2];
    [self watch:@"book opens" on:stage for:1.5 action:^{ [stage.shelf toggleBook:@"p4"]; }];

    NSScrollView *list = nil;
    for (NSScrollView *view in [stage viewsOfClass:NSScrollView.class in:stage.booksOutside.lastObject]) {
        if (NSHeight(view.documentView.frame) > 40000) list = view;
    }
    if (!list) return XCTFail(@"No list");
    __block CGFloat y = 0;
    [self watch:@"scrolling 3 s, 60 points a frame" on:stage for:3 action:^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 / 60 repeats:YES block:^(NSTimer *timer) {
            y += 60;
            [list.contentView scrollToPoint:NSMakePoint(0, y)];
            [list reflectScrolledClipView:list.contentView];
            if (y > 10000) [timer invalidate];
        }];
    }];
    [self watch:@"episode opens" on:stage for:1.5 action:^{ [stage.shelf openEpisode:400900 ofPodcast:@"p4"]; }];
    // As long as a feed may make it, with more links than anybody follows.
    let text = [NSMutableString new];
    let links = [NSMutableArray<LWEpisodeLink *> new];
    for (NSUInteger i = 0; text.length < 100000; i++) {
        let title = [NSString stringWithFormat:@"Seite Nummer %lu", i];
        [text appendFormat:@"Heute reden wir über Folge %lu und vieles mehr, siehe %@.\n", i, title];
        [links addObject:[[LWEpisodeLink alloc] initWithTitle:title address:[NSURL URLWithString:@"https://example.com/"]]];
    }
    let longest = example.episodes[@"p4"][3];
    longest.text = text;
    longest.links = links;
    [self watch:@"episode with 100,000 letters opens" on:stage for:3 action:^{ [stage.shelf openEpisode:longest.number ofPodcast:@"p4"]; }];
    [self watch:@"book closes" on:stage for:1.5 action:^{ [stage.shelf toggleBook:@"p4"]; }];
    [stage close];
}

@end
