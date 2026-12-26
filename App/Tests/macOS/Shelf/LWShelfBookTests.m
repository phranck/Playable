//
//  LWShelfBookTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWCoverPalette.h"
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
    // Links bring buttons of their own.
    for (LWShelfPodcast *podcast in self.stage.example.podcasts) podcast.website = nil;
}

- (void)tearDown { [self.stage close]; }

- (void)press:(NSString *)identifier { [[self.stage spineOf:identifier].spine accessibilityPerformPress]; }

- (void)pressEscape {
    [self.stage.window sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                                              windowNumber:self.stage.window.windowNumber context:nil characters:@"\x1b"
                               charactersIgnoringModifiers:@"\x1b" isARepeat:NO keyCode:53]];
}

- (BOOL)waitForStanding { return [self.stage waitFor:^BOOL{ return self.stage.booksOutside.lastObject.isStanding; }]; }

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
        for (NSString *key in @[@"text", @"subscribed", @"pinned", @"broadcast", @"liveSince", @"lastActivity", @"website", @"language", @"coverKey"]) {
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
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    let spine = [self.stage spineOf:@"p4"];
    XCTAssertFalse(spine.isOut);
    XCTAssertEqual(self.stage.window.firstResponder, spine.spine);
}

- (void)testAClickOnTheGapBesideOrOnTheCrossPutsItBack {
    NSArray<dispatch_block_t> *ways = @[^{ [self press:@"p4"]; }, ^{ [self.stage clickAt:self.stage.freePoint]; },
                                        ^{ [self.stage.booksOutside.firstObject.hotspots.lastObject accessibilityPerformPress]; }];
    for (dispatch_block_t way in ways) {
        [self press:@"p4"];
        XCTAssertTrue([self waitForStanding]);
        way();
        XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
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
    [self.stage clickAt:[content convertPoint:NSMakePoint(CGRectGetMaxX(place) - 12, CGRectGetMaxY(place) - 12) toView:nil]];
    XCTAssertTrue(self.stage.booksOutside.firstObject.isOut);
}

- (void)testItTurnsAroundInTheMiddle {
    [self press:@"p4"];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    [self.stage wait:0.3];
    let start = NSDate.date;
    [self press:@"p4"];
    XCTAssertEqual(self.stage.booksOutside.count, 1U);
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    XCTAssertLessThan(-start.timeIntervalSinceNow, 0.6);

    [self press:@"p4"];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    [self.stage wait:0.3];
    let book = self.stage.booksOutside.firstObject;
    [self press:@"p4"];
    [self.stage wait:0.1];
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    XCTAssertEqual(self.stage.booksOutside.firstObject, book);
}

- (void)testAnotherBroadcastDoesNotShortenTheWayOut {
    [self press:@"p4"];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    let start = NSDate.date;
    [self.stage wait:0.2];
    [self change:@"p3" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    XCTAssertTrue([self waitForStanding]);
    XCTAssertGreaterThan(-start.timeIntervalSinceNow, BOOK_DURATION_MS / 1000.0 - 0.1);
}

- (void)testAnotherBroadcastDoesNotShortenTheWayBack {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    let start = NSDate.date;
    [self press:@"p4"];
    [self.stage wait:0.2];
    [self change:@"p6" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    XCTAssertGreaterThan(-start.timeIntervalSinceNow, BOOK_DURATION_MS / 1000.0 - 0.1);
}

- (void)testAnotherBookSwapsBoth {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    [self press:@"p7"];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 2; }]);
    XCTAssertFalse(self.stage.booksOutside.firstObject.isOut);
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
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
        XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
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
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 1 && self.stage.booksOutside.firstObject.isStanding
        && [self.stage.booksOutside.firstObject.spine.podcast.identifier isEqualToString:@"p4"]; }]);
    let quiet = self.stage.booksOutside.firstObject.hotspots;
    XCTAssertEqual(quiet.count, 3U);
    XCTAssertEqualObjects(quiet[0].accessibilityLabel, NSLocalizedString(@"Subscribed", nil));
    [quiet[1] accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, @"pin p4");
}

/// The layers of a name below a layer.
static NSArray<CALayer *> *LayersNamed(NSString *name, CALayer *layer) {
    let found = [NSMutableArray<CALayer *> new];
    for (CALayer *part in layer.sublayers) {
        if ([part.name isEqualToString:name]) [found addObject:part];
        [found addObjectsFromArray:LayersNamed(name, part)];
    }
    return found;
}

- (void)testTheFrontNamesWhoMakesThePodcastAndLeadsToItsPages {
    let opened = [NSMutableArray<NSString *> new];
    self.stage.shelf.openLink = ^(NSURL *address) { [opened addObject:address.absoluteString]; };
    [self change:@"p4" with:^(LWShelfPodcast *podcast) {
        podcast.creator = @"Miriam Feld";
        podcast.website = [NSURL URLWithString:@"https://example.com/site"];
        podcast.twitter = [NSURL URLWithString:@"https://example.com/social"];
        podcast.chat = [NSURL URLWithString:@"https://example.com/chat"];
    }];
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    let book = self.stage.booksOutside.firstObject;
    let titles = [book.hotspots valueForKey:@"accessibilityLabel"];
    XCTAssertEqualObjects([titles subarrayWithRange:NSMakeRange(2, 3)],
                          (@[NSLocalizedString(@"Website", nil), NSLocalizedString(@"Twitter", nil), NSLocalizedString(@"Chat", nil)]));
    XCTAssertEqualObjects([[book.hotspots valueForKey:@"toolTip"] subarrayWithRange:NSMakeRange(2, 3)], [titles subarrayWithRange:NSMakeRange(2, 3)], @"A sign is explained");
    for (NSUInteger i = 2; i < 5; i++) {
        let hotspot = book.hotspots[i];
        XCTAssertTrue(CGSizeEqualToSize(hotspot.frame.size, CGSizeMake(BOOK_BUTTON_HEIGHT, BOOK_BUTTON_HEIGHT)), @"A sign stands on a round button");
        XCTAssertGreaterThanOrEqual(NSMinX(hotspot.frame), 34, @"Nothing covers the fold");
        [hotspot accessibilityPerformPress];
    }
    XCTAssertEqualObjects(opened, (@[@"https://example.com/site", @"https://example.com/social", @"https://example.com/chat"]));
    XCTAssertEqualObjects(self.stage.example.requests, @[]);
    XCTAssertTrue(book.isOut);

    let signs = LayersNamed(@"sign", book.layer);
    XCTAssertEqual(signs.count, 3U);
    for (CALayer *sign in signs) {
        XCTAssertTrue(CGSizeEqualToSize(sign.bounds.size, CGSizeMake(24, 24)), @"%@", NSStringFromRect(sign.bounds));
        XCTAssertEqual(CGRectGetMidX(sign.frame), CGRectGetMidX(sign.superlayer.bounds));
        XCTAssertEqual(CGRectGetMidY(sign.frame), CGRectGetMidY(sign.superlayer.bounds));
        XCTAssertGreaterThanOrEqual(CGImageGetWidth((__bridge CGImageRef)sign.contents), 24 * self.stage.shelf.window.backingScaleFactor, @"It is sharp");
    }

    let texts = [NSMutableArray<NSString *> new];
    for (NSView *view in [self.stage viewsOfClass:NSView.class in:book]) {
        if ([view.accessibilityRole isEqualToString:NSAccessibilityStaticTextRole] && [view.accessibilityValue isKindOfClass:NSString.class]) [texts addObject:view.accessibilityValue];
    }
    XCTAssertTrue([[texts componentsJoinedByString:@"|"] containsString:@"Miriam Feld"], @"%@", texts);
}

- (void)testAStandingFrontGetsItsButtonToListenWhenTheBroadcastStarts {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.firstObject.hotspots.count == 4; }]);
    XCTAssertEqual(self.stage.window.firstResponder, self.stage.booksOutside.firstObject.heading);
}

// MARK: - The digit of a podcast

- (NSArray<NSString *> *)buttons {
    let book = self.stage.booksOutside.lastObject;
    return book.isStanding ? [[book.hotspots valueForKey:@"accessibilityLabel"] subarrayWithRange:NSMakeRange(0, book.hotspots.count - 1)] : @[];
}

- (BOOL)waitForButtons:(NSArray<NSString *> *)titles { return [self.stage waitFor:^BOOL{ return [self.buttons isEqualToArray:titles]; }]; }

/// Opens a podcast without a broadcast that is kept in the shelf.
- (NSArray<NSString *> *)openPinnedWithDigit:(NSUInteger)digit {
    if (digit) self.stage.example.digits[@(digit)] = @"p4";
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.pinned = YES; }];
    [self press:@"p4"];
    NSString *name = digit ? [NSString stringWithFormat:@"⌘%lu", digit] : NSLocalizedString(@"Choose a digit", nil);
    return @[NSLocalizedString(@"Subscribed", nil), NSLocalizedString(@"In Shelf", nil), name];
}

static NSArray<NSString *> *AllDigits(void) { return @[@"⌘4", @"⌘5", @"⌘6", @"⌘7", @"⌘8", @"⌘9"]; }

- (void)testAPodcastInTheShelfShowsItsDigitAndOffersTheOthers {
    let titles = [self openPinnedWithDigit:5];
    XCTAssertTrue([self waitForButtons:titles]);
    let book = self.stage.booksOutside.lastObject;
    self.stage.example.digits[@7] = @"p2";
    [book.hotspots[2] accessibilityPerformPress];
    XCTAssertTrue([self waitForButtons:AllDigits()]);
    XCTAssertEqualObjects(book.hotspots[3].accessibilityHelp, self.stage.example.podcasts[2].name);
    XCTAssertNil(book.hotspots[2].accessibilityHelp);
    XCTAssertEqualObjects(self.stage.example.requests, @[]);

    [book.hotspots[3] accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests, @[@"digit 7 p4"]);
    XCTAssertTrue([self waitForButtons:titles]);
}

- (void)testTheDigitItHasLeavesEverythingAsItIs {
    let titles = [self openPinnedWithDigit:4];
    XCTAssertTrue([self waitForButtons:titles]);
    [self.stage.booksOutside.lastObject.hotspots[2] accessibilityPerformPress];
    XCTAssertTrue([self waitForButtons:AllDigits()]);
    [self.stage.booksOutside.lastObject.hotspots[0] accessibilityPerformPress];
    XCTAssertTrue([self waitForButtons:titles]);
    XCTAssertEqualObjects(self.stage.example.requests, @[]);
}

- (void)testEscapeClosesTheChoiceBeforeTheBook {
    let titles = [self openPinnedWithDigit:4];
    XCTAssertTrue([self waitForButtons:titles]);
    [self.stage.booksOutside.lastObject.hotspots[2] accessibilityPerformPress];
    XCTAssertTrue([self waitForButtons:AllDigits()]);
    [self pressEscape];
    XCTAssertTrue([self waitForButtons:titles]);
    [self pressEscape];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
}

- (void)testTheChoiceEndsWithItsBook {
    let titles = [self openPinnedWithDigit:4];
    XCTAssertTrue([self waitForButtons:titles]);
    [self.stage.booksOutside.lastObject.hotspots[2] accessibilityPerformPress];
    XCTAssertTrue([self waitForButtons:AllDigits()]);
    [self.stage.booksOutside.lastObject.hotspots.lastObject accessibilityPerformPress];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    [self press:@"p4"];
    XCTAssertTrue([self waitForButtons:titles]);

    [self.stage.booksOutside.lastObject.hotspots[2] accessibilityPerformPress];
    XCTAssertTrue([self waitForButtons:AllDigits()]);
    [self press:@"p5"];
    XCTAssertTrue([self waitForButtons:(@[NSLocalizedString(@"Subscribed", nil), NSLocalizedString(@"Put in Shelf", nil)])]);
    [self press:@"p4"];
    XCTAssertTrue([self waitForButtons:titles]);
}

- (void)testTheFocusFollowsTheChoiceOfADigit {
    let titles = [self openPinnedWithDigit:6];
    XCTAssertTrue([self waitForButtons:titles]);
    let book = self.stage.booksOutside.lastObject;
    [self.stage.window makeFirstResponder:book.hotspots[2]];
    [self.stage press:@" " modifiers:0];
    XCTAssertTrue([self waitForButtons:AllDigits()]);
    XCTAssertEqual(self.stage.window.firstResponder, book.hotspots[2]);
    [self.stage.window makeFirstResponder:book.hotspots[5]];
    [self.stage press:@"\r" modifiers:0];
    XCTAssertEqualObjects(self.stage.example.requests, @[@"digit 9 p4"]);
    XCTAssertTrue([self waitForButtons:titles]);
    XCTAssertEqual(self.stage.window.firstResponder, book.hotspots[2]);
}

- (void)testAPodcastBeyondTheSixthCanStillGetADigit {
    let titles = [self openPinnedWithDigit:0];
    XCTAssertTrue([self waitForButtons:titles]);
    [self.stage.booksOutside.lastObject.hotspots[2] accessibilityPerformPress];
    XCTAssertTrue([self waitForButtons:AllDigits()]);
}

- (void)testOpeningASheetPutsTheBookBack {
    [self press:@"p4"];
    XCTAssertTrue([self waitForStanding]);
    [self.stage.shelf togglePage:LWShelfPageToday];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageToday);
}

// MARK: - Live

- (void)testGoingLiveMovesFinishedPicturesOnly {
    let ids = @[@"p3", @"p4", @"p5", @"p6", @"p7"];
    let width = NSWidth([self.stage spineOf:@"p4"].frame);
    let silent = [self.stage spineOf:@"p4"].picture;
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return [self.stage spineOf:@"p4"].picture != silent; }]);

    let pictures = [NSMutableArray new];
    for (NSString *identifier in ids) [pictures addObject:[self.stage spineOf:identifier].picture];
    let end = [NSDate dateWithTimeIntervalSinceNow:0.45];
    while (end.timeIntervalSinceNow > 0) {
        [self.stage wait:0.02];
        for (NSUInteger i = 0; i < ids.count; i++) XCTAssertEqual([self.stage spineOf:ids[i]].picture, pictures[i]);
    }
    let spine = [self.stage spineOf:@"p4"];
    XCTAssertEqual(NSWidth(spine.frame), width);
    XCTAssertFalse(spine.listen.isHidden);
    XCTAssertTrue(CGRectContainsRect(spine.bounds, spine.listen.frame));
    XCTAssertEqualWithAccuracy(spine.seenGrowth, 1.0115, 0.0005, @"It stands a little in front of the others");
    XCTAssertGreaterThan(spine.layer.zPosition, [self.stage spineOf:@"p5"].layer.zPosition);
}

- (void)testTheMinutesRunFromTheFirstBroadcastToTheLast {
    for (NSString *identifier in @[@"p0", @"p1", @"p2"]) {
        [self change:identifier with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastNone; }];
    }
    XCTAssertTrue([self.stage waitFor:^BOOL{ return ![self.stage.shelf valueForKey:@"minute"]; }]);

    [self change:@"p4" with:^(LWShelfPodcast *podcast) {
        podcast.broadcast = LWShelfBroadcastLive;
        podcast.liveSince = NSDate.date;
    }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return [[self.stage.shelf valueForKey:@"minute"] isValid]; }]);
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastNone; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return ![self.stage.shelf valueForKey:@"minute"]; }]);
}

- (void)testTheRoundButtonListensWithoutOpeningAnything {
    [[self.stage spineOf:@"p0"].listen accessibilityPerformPress];
    [self.stage wait:0.3];
    XCTAssertEqualObjects(self.stage.example.requests, (@[@"listen p0"]));
    XCTAssertNil(self.stage.shelf.state.openBook);
    XCTAssertTrue([self.stage spineOf:@"p4"].listen.isHidden);
}

- (void)testAnEndedBroadcastKeepsItsPlaceUntilTheNextClick {
    let place = [self.stage spineOf:@"p0"].frame;
    [self change:@"p0" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastNone; podcast.subscribed = NO; }];
    [self.stage wait:0.8];
    XCTAssertTrue(CGRectEqualToRect([self.stage spineOf:@"p0"].frame, place));
    [self.stage clickAt:self.stage.freePoint];
    [self.stage wait:0.8];
    XCTAssertNil([self.stage spineOf:@"p0"]);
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

- (void)testAPodcastFadesBeforeItLeaves {
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.subscribed = NO; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.shelf.state.books.count == 11 && [self.stage spineOf:@"p4"].spine.isHidden; }]);
    XCTAssertNotNil([self.stage spineOf:@"p4"].picture);
    XCTAssertTrue([self.stage waitFor:^BOOL{ return ![self.stage spineOf:@"p4"]; }]);

    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.subscribed = YES; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return [self.stage spineOf:@"p4"].picture != nil; }]);
}

/// Whether every spine shows a picture that was painted for the width it has.
- (void)assertEveryPictureFits {
    for (LWShelfPodcast *podcast in self.stage.shelf.state.books) {
        let spine = [self.stage spineOf:podcast.identifier];
        let width = CGImageGetWidth((__bridge CGImageRef)spine.picture) / self.stage.window.backingScaleFactor;
        XCTAssertEqualWithAccuracy(width, NSWidth(spine.frame), 1, @"%@", podcast.name);
    }
}

- (void)testACoverThatArrivesBeforeTheShelfMovesShowsPicturesThatFit {
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.subscribed = NO; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return ![self.stage spineOf:@"p4"]; }]);
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.subscribed = YES; }];
    [self.stage wait:1.5];
    XCTAssertEqual(self.stage.shelf.state.books.count, 12U);
    [self assertEveryPictureFits];
}

- (void)testAWindowThatIsWatchedAgainBeforeTheShelfMovesShowsPicturesThatFit {
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    self.stage.watched = NO;
    self.stage.watched = YES;
    [self.stage wait:1.5];
    [self assertEveryPictureFits];
}

- (void)testABookThatComesBackWhilstItLeavesCanBeUsed {
    let spine = [self.stage spineOf:@"p0"];
    [self change:@"p0" with:^(LWShelfPodcast *podcast) { podcast.subscribed = NO; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return spine.spine.isHidden && spine.listen.isHidden; }]);
    [self change:@"p0" with:^(LWShelfPodcast *podcast) { podcast.subscribed = YES; }];
    [self.stage wait:1.2];
    XCTAssertEqual([self.stage spineOf:@"p0"], spine);
    XCTAssertFalse(spine.spine.isHidden);
    XCTAssertFalse(spine.listen.isHidden);
}

// MARK: - Covers and languages

- (void)testAMissingCoverIsAskedForAgainWithTheNextChange {
    self.stage.example.withholdsCovers = YES;
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.subscribed = NO; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return ![self.stage spineOf:@"p4"]; }]);
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.subscribed = YES; }];
    [self.stage wait:1];
    XCTAssertTrue([self.stage spineOf:@"p4"].book.cover == NULL);

    self.stage.example.withholdsCovers = NO;
    [self.stage.example announceChange];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return [self.stage spineOf:@"p4"].book.cover != NULL; }]);
    let asked = [self.stage.example.coverRequests countForObject:@"p4"];
    [self.stage.example announceChange];
    [self.stage wait:0.3];
    XCTAssertEqual([self.stage.example.coverRequests countForObject:@"p4"], asked, @"A cover that arrived is not loaded again");
}

- (void)testAChangedCoverIsLoaded {
    let before = [self.stage spineOf:@"p4"].book.cover;
    XCTAssertTrue(before != NULL);
    [self change:@"p4" with:^(LWShelfPodcast *podcast) { podcast.coverKey = @"another"; }];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return [self.stage spineOf:@"p4"].book.cover != before; }]);
}

/// Gives a podcast a book that is light where its present one is not, or the other way round, as the catalog does once it knows the feed.
- (void)giveAnotherBookTo:(NSString *)identifier {
    NSString *book;
    for (NSUInteger i = 0; !book; i++) {
        let other = [NSString stringWithFormat:@"book-%lu", i];
        if (book_prefers_light(other.UTF8String) != book_prefers_light(identifier.UTF8String)) book = other;
    }
    [LWCoverPalette.sharedPalette useBook:book forPodcast:identifier];
    [self addTeardownBlock:^{ [LWCoverPalette.sharedPalette useBook:identifier forPodcast:identifier]; }];
    [self change:identifier with:^(LWShelfPodcast *podcast) { podcast.bookID = book; }];
}

- (void)testASpineTakesTheColorsOfItsNewBook {
    let spine = [self.stage spineOf:@"p4"];
    XCTAssertTrue(spine.book.cover != NULL);
    let before = spine.book.groundColor;
    let asked = [self.stage.example.coverRequests countForObject:@"p4"];
    [self giveAnotherBookTo:@"p4"];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return spine.book.groundColor != before; }]);
    let expected = [LWCoverPalette.sharedPalette colorsForPodcast:@"p4" name:spine.podcast.name cover:spine.book.cover];
    XCTAssertEqual(spine.book.groundColor, expected.ground);
    XCTAssertEqual(spine.book.inkColor, expected.ink);
    XCTAssertEqual([self.stage.example.coverRequests countForObject:@"p4"], asked, @"The cover is still the same");
}

- (void)testASpineWithoutACoverTakesTheColorsOfItsNewBook {
    let spine = [self.stage spineOf:@"p3"];
    XCTAssertTrue(spine.book.cover == NULL);
    [self giveAnotherBookTo:@"p3"];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return spine.book.groundColor == LWCoverColorsFromName(spine.podcast.bookID, spine.podcast.name).ground; }]);
}

- (void)testAnEnglishPodcastReadsFromTopToBottomFromTheFirstPictureOn {
    let podcast = [[LWShelfPodcast alloc] initWithIdentifier:@"p900" name:@"Railway Stories"];
    podcast.text = @"Every week two friends talk about the history of railways and the people who built them.";
    podcast.subscribed = YES;
    self.stage.example.podcasts = [self.stage.example.podcasts arrayByAddingObject:podcast];
    [self.stage.example announceChange];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return [self.stage spineOf:@"p900"].picture != nil; }]);
    XCTAssertTrue([self.stage spineOf:@"p900"].book.isEnglish);
    XCTAssertFalse([self.stage spineOf:@"p4"].book.isEnglish);
}

- (void)testVoiceOverFindsTheBooksFromLeftToRight {
    let names = [NSMutableArray<NSString *> new];
    var right = 0.0;
    for (LWBookSpineView *view in self.stage.bookSpines) {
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
    XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    XCTAssertTrue(self.stage.booksOutside.firstObject.isStanding);
    [self press:@"p4"];
    XCTAssertEqual(self.stage.booksOutside.count, 0U);
}

- (void)testTheMenuOffersWhatIsPossible {
    for (LWShelfPodcast *podcast in self.stage.example.podcasts) podcast.website = [NSURL URLWithString:@"https://example.com/site"];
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
