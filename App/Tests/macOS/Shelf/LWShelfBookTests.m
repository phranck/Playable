//
//  LWShelfBookTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWLiveBars.h"
#import "LWShelfStage.h"
#import "Macros.h"

/// The books of the shelf in a window that nobody sees.
@interface LWShelfBookTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@end

@implementation LWShelfBookTests

- (void)setUp {
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:12 dark:NO];
    self.stage.shelf.prefersNoMotion = NO;
}

- (void)tearDown { [self.stage close]; }

- (void)press:(NSString *)identifier { [[self.stage spineOf:identifier].spine accessibilityPerformPress]; }

- (void)pressEscape {
    [self.stage.window sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                              windowNumber:self.stage.window.windowNumber context:nil characters:@"\x1b"
                               charactersIgnoringModifiers:@"\x1b" isARepeat:NO keyCode:53]];
}

/// Waits until something is so, at most three seconds.
- (BOOL)waitFor:(BOOL (^)(void))condition {
    for (NSUInteger i = 0; i < 300 && !condition(); i++) [self.stage wait:0.01];
    return condition();
}

- (BOOL)waitForStanding { return [self waitFor:^BOOL{ return self.stage.booksOutside.lastObject.isStanding; }]; }

- (NSArray<LWLiveBars *> *)barsOf:(NSString *)identifier {
    return [[self.stage spineOf:identifier].controls.sublayers filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(CALayer *layer, NSDictionary *bindings) {
        return [layer isKindOfClass:LWLiveBars.class];
    }]];
}

/// Changes one podcast without touching the one the shelf already holds.
- (void)change:(NSString *)identifier with:(void (^)(LWShelfPodcast *podcast))change {
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];
    for (LWShelfPodcast *old in self.stage.example.podcasts) {
        let podcast = [[LWShelfPodcast alloc] initWithIdentifier:old.identifier name:old.name];
        for (NSString *key in @[@"text", @"subscribed", @"pinned", @"broadcast", @"liveSince", @"lastActivity", @"website"]) {
            [podcast setValue:[old valueForKey:key] forKey:key];
        }
        if ([old.identifier isEqualToString:identifier]) change(podcast);
        [podcasts addObject:podcast];
    }
    self.stage.example.podcasts = podcasts;
    [self.stage.example announceChange];
}

// MARK: - Pulling out

- (void)testAClickPullsTheBookOutAndEscapePutsItBack {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    let book = self.stage.booksOutside.firstObject;
    XCTAssertEqualObjects(book.spine.podcast.identifier, @"p4");
    XCTAssertTrue(book.spine.isOut);
    XCTAssertTrue(book.spine.spine.accessibilityExpanded);
    XCTAssertEqual(self.stage.window.firstResponder, book.heading);
    XCTAssertEqualObjects(book.heading.accessibilityLabel, book.spine.podcast.name);

    [self pressEscape];
    XCTAssertFalse(book.isOut);
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    let spine = [self.stage spineOf:@"p4"];
    XCTAssertFalse(spine.isOut);
    XCTAssertEqual(self.stage.window.firstResponder, spine.spine);
}

- (void)testAClickOnTheGapBesideOrOnTheCrossPutsItBack {
    NSArray<dispatch_block_t> *ways = @[^{ [self press:@"p4"]; }, ^{ [self.stage.shelf mouseDown:NSEvent.new]; },
                                        ^{ [self.stage.booksOutside.firstObject.hotspots.lastObject accessibilityPerformPress]; }];
    for (dispatch_block_t way in ways) {
        [self press:@"p4"];
        XCTAssertTrue([self waitForStanding]);
        way();
        XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    }
}

- (void)testAClickOnTheFrontDoesNothing {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    let content = self.stage.window.contentView;
    let place = self.stage.booksOutside.firstObject.place;
    let hit = [content hitTest:[content convertPoint:NSMakePoint(CGRectGetMaxX(place) - 12, CGRectGetMaxY(place) - 12) toView:content.superview]];
    XCTAssertNotNil(hit);
    XCTAssertNotEqual(hit, content);
    [hit mouseDown:NSEvent.new];
    XCTAssertTrue(self.stage.booksOutside.firstObject.isOut);
}

- (void)testItTurnsAroundInTheMiddle {
    [self press:@"p4"];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    [self.stage wait:0.3];
    let start = NSDate.date;
    [self press:@"p4"];
    XCTAssertEqual(self.stage.booksOutside.count, 1U);
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    XCTAssertLessThan(-start.timeIntervalSinceNow, 0.6);

    [self press:@"p4"];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    [self.stage wait:0.3];
    let book = self.stage.booksOutside.firstObject;
    [self press:@"p4"];
    [self.stage wait:0.1];
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    XCTAssertEqual(self.stage.booksOutside.firstObject, book);
}

- (void)testAnotherBookSwapsBoth {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    [self press:@"p7"];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 2; }]);
    XCTAssertFalse(self.stage.booksOutside.firstObject.isOut);
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    XCTAssertTrue([self waitForStanding]);
    XCTAssertEqualObjects(self.stage.booksOutside.firstObject.spine.podcast.identifier, @"p7");
}

- (void)testNoFrontStaysInMemoryAfterTheBookIsBack {
    __weak LWBookView *book;
    @autoreleasepool {
        [self press:@"p4"];
        XCTAssertTrue([self waitForStanding]);
        book = self.stage.booksOutside.firstObject;
        [self press:@"p4"];
        XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
        [self.stage wait:0.3];
    }
    XCTAssertNil(book);
}

- (void)testTheButtonsOnTheFrontAskTheSource {
    [self press:@"p1"];
    XCTAssertTrue([self waitForStanding]);
    let hotspots = self.stage.booksOutside.firstObject.hotspots;
    XCTAssertEqual(hotspots.count, 4U);
    for (NSUInteger i = 0; i < 3; i++) [hotspots[i] accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests, (@[@"listen p1", @"subscribe p1", @"pin p1"]));
    XCTAssertTrue(self.stage.booksOutside.firstObject.isOut);

    [self press:@"p4"];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1 && self.stage.booksOutside.firstObject.isStanding
        && [self.stage.booksOutside.firstObject.spine.podcast.identifier isEqualToString:@"p4"]; }]);
    let quiet = self.stage.booksOutside.firstObject.hotspots;
    XCTAssertEqual(quiet.count, 3U);
    XCTAssertEqualObjects(quiet[0].accessibilityLabel, NSLocalizedString(@"Subscribed", nil));
    [quiet[1] accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, @"pin p4");
}

- (void)testAStandingFrontGetsItsButtonToListenWhenTheBroadcastStarts {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.firstObject.hotspots.count == 4; }]);
    XCTAssertEqual(self.stage.window.firstResponder, self.stage.booksOutside.firstObject.heading);
}

- (void)testOpeningASheetPutsTheBookBack {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    [self.stage.shelf togglePage:LWShelfPageToday];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageToday);
}

// MARK: - Live

- (void)testGoingLiveMovesFinishedPicturesOnly {
    let ids = @[@"p3", @"p4", @"p5", @"p6", @"p7"];
    let width = NSWidth([self.stage spineOf:@"p4"].frame);
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    XCTAssertTrue([self waitFor:^BOOL{ return NSWidth([self.stage spineOf:@"p4"].frame) > 1.8 * width; }]);

    let pictures = [NSMutableArray new];
    for (NSString *identifier in ids) [pictures addObject:[self.stage spineOf:identifier].picture];
    let end = [NSDate dateWithTimeIntervalSinceNow:0.45];
    while (end.timeIntervalSinceNow > 0) {
        [self.stage wait:0.02];
        for (NSUInteger i = 0; i < ids.count; i++) XCTAssertEqual([self.stage spineOf:ids[i]].picture, pictures[i]);
    }
    // The narrower ones were ready before the motion and are exchanged once they are covered.
    [self.stage wait:0.4];
    XCTAssertNotEqual([self.stage spineOf:@"p5"].picture, pictures[2]);
    XCTAssertFalse([self.stage spineOf:@"p4"].listen.isHidden);
}

- (void)testTheRoundButtonListensWithoutOpeningAnything {
    [[self.stage spineOf:@"p0"].listen accessibilityPerformPress];
    [self.stage wait:0.3];
    XCTAssertEqualObjects(self.stage.example.requests, (@[@"listen p0"]));
    XCTAssertNil(self.stage.shelf.state.openBook);
    XCTAssertTrue([self.stage spineOf:@"p4"].listen.isHidden);
}

- (void)testAnEndedBroadcastKeepsItsPlaceUntilTheNextClick {
    let width = NSWidth([self.stage spineOf:@"p0"].frame);
    [self change:@"p0" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastNone; }];
    [self.stage wait:0.8];
    XCTAssertEqual(NSWidth([self.stage spineOf:@"p0"].frame), width);
    [self.stage.shelf mouseDown:NSEvent.new];
    [self.stage wait:0.8];
    XCTAssertLessThan(NSWidth([self.stage spineOf:@"p0"].frame), width / 1.8);
}

- (void)testBarsMoveOnlyWhilstSomebodyLooks {
    let bars = [self barsOf:@"p0"].firstObject;
    XCTAssertTrue(bars.isSwinging);
    self.stage.watched = NO;
    XCTAssertFalse(bars.isSwinging);
    XCTAssertNil(bars.sublayers.firstObject.animationKeys);
    self.stage.watched = YES;
    XCTAssertTrue(bars.isSwinging);
    self.stage.shelf.prefersNoMotion = YES;
    XCTAssertFalse(bars.isSwinging);
}

- (void)testTheBarsOfWhatIsHeardFollowTheSound {
    self.stage.example.listeningID = @"p0";
    [self.stage.example announceChange];
    [self.stage wait:0.8];
    let bars = [self barsOf:@"p0"].firstObject;
    XCTAssertFalse(bars.isSwinging);
    XCTAssertEqual([self.stage.example sendLevels:(@[@1, @1, @0.5, @0.5, @0.2, @0.2, @0.9, @0.9, @0.1, @0.1])], 1U);
    XCTAssertEqualWithAccuracy(bars.sublayers[1].transform.m22, 0.5, 0.01);

    self.stage.watched = NO;
    XCTAssertEqual([self.stage.example sendLevels:(@[@1])], 0U);
}

// MARK: - Pointer

- (void)testAMovedShelfForgetsThePointer {
    let spine = [self.stage spineOf:@"p4"];
    [spine.spine pointerIsOver:YES down:NO];
    [self.stage wait:0.3];
    XCTAssertGreaterThan(spine.seenGrowth, 1.02);
    XCTAssertGreaterThan(spine.layer.zPosition, [self.stage spineOf:@"p5"].layer.zPosition);
    [self.stage.shelf togglePage:LWShelfPageToday];
    [self.stage wait:1.2];
    XCTAssertFalse(spine.spine.isOver);
    XCTAssertEqualWithAccuracy(spine.seenGrowth, 1, 0.001);
}

// MARK: - Coming and going

- (void)testAPodcastLeavesWhenItsNeighborsHaveCoveredIt {
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.subscribed = NO; }];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.shelf.state.books.count == 11 && [self.stage spineOf:@"p4"].spine.isHidden; }]);
    XCTAssertNotNil([self.stage spineOf:@"p4"].picture);
    XCTAssertTrue([self waitFor:^BOOL{ return ![self.stage spineOf:@"p4"]; }]);

    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.subscribed = YES; }];
    XCTAssertTrue([self waitFor:^BOOL{ return [self.stage spineOf:@"p4"].picture != nil; }]);
}

- (void)testVoiceOverFindsTheBooksFromLeftToRight {
    let names = [NSMutableArray<NSString *> new];
    var right = 0.0;
    for (LWBookSpineView *view in self.stage.shelf.subviews) {
        if (![view isKindOfClass:LWBookSpineView.class]) continue;
        XCTAssertGreaterThan(NSMinX(view.frame), right);
        right = NSMinX(view.frame);
        [names addObject:view.podcast.name];
    }
    XCTAssertEqualObjects(names, [self.stage.shelf.state.books valueForKey:@"name"]);
    XCTAssertTrue([[self.stage spineOf:@"p1"].spine.accessibilityLabel hasPrefix:@"Chaosradio, "]);
    XCTAssertTrue([[self.stage spineOf:@"p1"].listen.accessibilityLabel containsString:@"Chaosradio"]);
}

- (void)testReducedMotionPutsTheBookThereAtOnce {
    self.stage.shelf.prefersNoMotion = YES;
    [self press:@"p4"];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    XCTAssertTrue(self.stage.booksOutside.firstObject.isStanding);
    [self press:@"p4"];
    XCTAssertEqual(self.stage.booksOutside.count, 0U);
}

- (void)testTheMenuOffersWhatIsPossible {
    let live = [self.stage spineOf:@"p0"].spine.contextMenu();
    XCTAssertEqual(live.itemArray.count, 6U);
    let quiet = [self.stage spineOf:@"p4"].spine.contextMenu();
    XCTAssertEqual(quiet.itemArray.count, 5U);
    [quiet performActionForItemAtIndex:0];
    XCTAssertEqualObjects(self.stage.example.requests, (@[@"subscribe p4"]));
}

- (void)testAResizeKeepsTheStandingBookInPlace {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    [self.stage.window setFrame:NSMakeRect(-9000, 0, 1100, 700) display:YES];
    [self.stage wait:0.5];
    let book = self.stage.booksOutside.firstObject;
    XCTAssertTrue(book.isStanding);
    XCTAssertLessThan(CGRectGetHeight(book.place), 700);
    XCTAssertEqual(NSMaxX([self.stage spineOf:@"p4"].frame) > 0, YES);
}

@end
