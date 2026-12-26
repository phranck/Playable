//
//  LWShelfCarryTests.m
//  A book that is held lifts and is carried to another place, and only then.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWCarriedBook.h"
#import "LWShelfMotion.h"
#import "LWShelfStage.h"
#import "Macros.h"

@interface LWShelfCarryTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@property (nonatomic, strong) NSUserDefaults *defaults;
@end

@implementation LWShelfCarryTests

- (void)setUp { [self standWithSubscriptions:14 width:1480]; }

- (void)standWithSubscriptions:(NSUInteger)count width:(CGFloat)width {
    [self.stage close];
    let example = [LWShelfExample exampleWithSubscriptions:count];
    for (LWShelfPodcast *podcast in example.podcasts) podcast.broadcast = LWShelfBroadcastNone;
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(width, 900) example:example dark:NO];
    self.stage.shelf.prefersNoMotion = NO;
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    [self.defaults removePersistentDomainForName:self.className];
    self.stage.shelf.sorting = [[LWShelfSorting alloc] initWithDefaults:self.defaults];
    [self.stage wait:0.8];
}

- (void)tearDown {
    [self.stage close];
    self.stage = nil;
    [self.defaults removePersistentDomainForName:self.className];
}

// MARK: - What a hand does

- (NSArray<NSString *> *)order { return [self.stage.shelf.state.books valueForKey:@"identifier"]; }

- (LWBookSpineView *)bookAt:(NSUInteger)index { return [self.stage spineOf:self.order[index]]; }

- (NSPoint)middleOf:(NSView *)view { return [view convertPoint:NSMakePoint(NSMidX(view.bounds), NSMidY(view.bounds)) toView:nil]; }

- (LWCarriedBook *)carried { return [self.stage.shelf valueForKey:@"carried"]; }

/// Presses a book and waits until it lifts.
- (NSPoint)lift:(LWBookSpineView *)spine {
    let point = [self middleOf:spine];
    [self.stage send:NSEventTypeLeftMouseDown at:point];
    [self.stage wait:0.45];
    return point;
}

/// Carries whatever is held over a way, in steps like those of a hand.
- (NSPoint)carryFrom:(NSPoint)point by:(CGFloat)way {
    for (NSUInteger step = 1; step <= 10; step++) {
        [self.stage send:NSEventTypeLeftMouseDragged at:NSMakePoint(point.x + way * step / 10, point.y)];
        [self.stage wait:0.01];
    }
    return NSMakePoint(point.x + way, point.y);
}

- (void)letGoAt:(NSPoint)point {
    [self.stage send:NSEventTypeLeftMouseUp at:point];
    XCTAssertTrue([self.stage waitFor:^{ return (BOOL)(self.carried == nil && !self.stage.shelf.isGliding); }]);
}

- (void)press:(NSString *)key modifiers:(NSEventModifierFlags)modifiers { [self.stage press:key modifiers:modifiers]; }

/// The order without one book, and with it at another place.
- (NSArray<NSString *> *)orderWith:(NSString *)book at:(NSUInteger)index {
    let order = [self.order mutableCopy];
    [order removeObject:book];
    [order insertObject:book atIndex:index];
    return order;
}

// MARK: - Holding

- (void)testABookLiftsAfterItWasHeld {
    let spine = [self bookAt:3];
    let place = spine.place;
    let point = [self middleOf:spine];
    [self.stage send:NSEventTypeLeftMouseDown at:point];
    [self.stage wait:0.1];
    XCTAssertNil(self.carried);
    [self.stage wait:0.4];

    XCTAssertEqual(self.carried.spine, spine);
    XCTAssertEqualWithAccuracy(CGRectGetMinY(self.carried.layer.frame), CGRectGetMinY(place) - 7, 0.01);
    XCTAssertEqualWithAccuracy(CGRectGetMinX(self.carried.layer.frame), CGRectGetMinX(place), 0.01);
    [self letGoAt:point];

    XCTAssertTrue(CGRectEqualToRect(spine.place, place));
    XCTAssertNil(self.stage.shelf.state.openBook);
    XCTAssertEqual(self.stage.drags.count, 0U);
    XCTAssertEqual(self.stage.shelf.sorting.kind, LWShelfOrderKindAlphabet);
}

- (void)testDraggingAtOnceMovesTheWindowAndNoBook {
    let order = self.order;
    let point = [self middleOf:[self bookAt:3]];
    [self.stage dragFrom:point];
    [self.stage wait:0.5];
    XCTAssertEqual(self.stage.drags.count, 1U);
    XCTAssertNil(self.carried);
    XCTAssertEqualObjects(self.order, order);
}

- (void)testAClickStillOpensTheBook {
    let spine = [self bookAt:3];
    [self.stage clickAt:[self middleOf:spine]];
    [self.stage wait:0.6];
    XCTAssertEqualObjects(self.stage.shelf.state.openBook.identifier, spine.podcast.identifier);
    XCTAssertNil(self.carried);
}

- (void)testABookThatIsOutIsNotLifted {
    let spine = [self bookAt:3];
    let point = [self middleOf:spine];
    [self.stage.shelf toggleBook:spine.podcast.identifier];
    [self.stage wait:1.5];
    [self.stage send:NSEventTypeLeftMouseDown at:point];
    [self.stage wait:0.5];
    XCTAssertNil(self.carried);
    [self.stage send:NSEventTypeLeftMouseUp at:point];
}

// MARK: - Carrying

- (void)testNeighborsMakeRoomWhilstABookIsCarried {
    let spine = [self bookAt:3];
    let book = spine.podcast.identifier;
    let wanted = [self orderWith:book at:5];
    let way = CGRectGetMidX([self bookAt:5].place) - CGRectGetMidX(spine.place);
    let point = [self carryFrom:[self lift:spine] by:way];

    XCTAssertEqualObjects(self.order, wanted);
    XCTAssertEqual(self.stage.drags.count, 0U);
    // Nobody but the listener keeps an order.
    XCTAssertEqualObjects([[LWShelfSorting alloc] initWithDefaults:self.defaults].ownOrder[@"left"], @[]);
    [self letGoAt:point];

    XCTAssertEqualObjects(self.order, wanted);
    XCTAssertEqual(self.stage.shelf.sorting.kind, LWShelfOrderKindOwn);
    let kept = [[LWShelfSorting alloc] initWithDefaults:self.defaults];
    XCTAssertEqualObjects([kept.ownOrder[@"left"] arrayByAddingObjectsFromArray:kept.ownOrder[@"right"]], wanted);
    XCTAssertNil(self.stage.shelf.state.openBook);
}

- (void)testABookGoesToTheOtherGroup {
    let spine = [self bookAt:3];
    let book = spine.podcast.identifier;
    let last = [self bookAt:self.order.count - 1];
    [self letGoAt:[self carryFrom:[self lift:spine] by:CGRectGetMidX(last.place) - CGRectGetMidX(spine.place)]];
    XCTAssertEqualObjects(self.order.lastObject, book);
    XCTAssertEqualObjects([self.stage.shelf.sorting sidesOfBooks:self.stage.shelf.state.books][book], @(LWShelfSideRight));
}

- (void)testTheLastBookOfAGroupLeansAfterwards {
    let spine = [self bookAt:0];
    var last = 0U;
    while ([self bookAt:last].frameCenterRotation == 0) last++;
    let leaning = [self bookAt:last];
    let way = CGRectGetMidX(leaning.place) + 5 - CGRectGetMidX(spine.place);
    let point = [self carryFrom:[self lift:spine] by:way];
    [self.stage wait:1];
    XCTAssertEqualObjects(self.order[last], spine.podcast.identifier);
    XCTAssertEqual(spine.frameCenterRotation, 0);
    XCTAssertEqual(leaning.frameCenterRotation, 0);
    [self letGoAt:point];
    XCTAssertNotEqual(spine.frameCenterRotation, 0);
}

- (void)testABookLetGoOutsideOfTheRowReturns {
    let order = self.order;
    let spine = [self bookAt:3];
    let place = spine.place;
    let point = [self lift:spine];
    let far = [self carryFrom:point by:-point.x + 20];
    XCTAssertEqualObjects(self.order, order);
    [self letGoAt:far];
    XCTAssertEqualObjects(self.order, order);
    XCTAssertTrue(CGRectEqualToRect(spine.place, place));
    XCTAssertEqual(self.stage.shelf.sorting.kind, LWShelfOrderKindAlphabet);
}

- (void)testEscapePutsTheBookBack {
    let order = self.order;
    let spine = [self bookAt:3];
    let point = [self carryFrom:[self lift:spine] by:300];
    XCTAssertNotEqualObjects(self.order, order);
    [self press:@"\x1b" modifiers:0];
    XCTAssertEqualObjects(self.order, order);
    [self letGoAt:point];
    XCTAssertEqualObjects(self.order, order);
    XCTAssertNil(self.stage.shelf.state.openBook);
}

- (void)testAPressThatIsLostPutsTheBookBack {
    let order = self.order;
    [self carryFrom:[self lift:[self bookAt:3]] by:300];
    let free = self.stage.freePoint;
    [self.stage send:NSEventTypeLeftMouseDown at:free];
    XCTAssertEqualObjects(self.order, order);
    [self letGoAt:free];
}

- (void)testABookReturnsOnceTheWindowOrTheAppLosesTheFocus {
    let order = self.order;
    for (NSNotificationName name in @[NSWindowDidResignKeyNotification, NSApplicationDidResignActiveNotification]) {
        let sender = [name isEqualToString:NSWindowDidResignKeyNotification] ? self.stage.window : NSApp;
        let point = [self carryFrom:[self lift:[self bookAt:3]] by:300];
        XCTAssertNotEqualObjects(self.order, order);
        [NSNotificationCenter.defaultCenter postNotificationName:name object:sender];
        XCTAssertNil(self.carried);
        XCTAssertEqualObjects(self.order, order);
        [self letGoAt:point];
        XCTAssertEqual(self.stage.shelf.sorting.kind, LWShelfOrderKindAlphabet);

        // Nor does a press lift a book that lost the focus before.
        let press = [self middleOf:[self bookAt:3]];
        [self.stage send:NSEventTypeLeftMouseDown at:press];
        [NSNotificationCenter.defaultCenter postNotificationName:name object:sender];
        [self.stage wait:0.45];
        XCTAssertNil(self.carried);
        [self.stage send:NSEventTypeLeftMouseUp at:press];
        XCTAssertNil(self.stage.shelf.state.openBook);
    }
}

/// Lets a podcast join or leave whilst a book is carried, and brings the book back to its place.
- (void)testNewsDuringACarryAreNoOwnOrder {
    let example = self.stage.example;
    let all = example.podcasts;
    let guest = [self bookAt:6].podcast.identifier;
    let less = [all filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"identifier != %@", guest]];
    for (NSArray<LWShelfPodcast *> *podcasts in @[less, all]) {
        let spine = [self bookAt:3];
        let start = [self lift:spine];
        let point = [self carryFrom:start by:100];
        example.podcasts = podcasts;
        [example announceChange];
        [self.stage wait:0.8];
        [self letGoAt:[self carryFrom:point by:start.x - point.x]];
        XCTAssertEqual(self.stage.shelf.sorting.kind, LWShelfOrderKindAlphabet);
        XCTAssertEqual([self.order indexOfObject:spine.podcast.identifier], 3U);
    }
}

- (void)testABookThatSharesItsIDMovesAlone {
    let spine = [self bookAt:3];
    let book = spine.podcast.identifier, twin = [self bookAt:6].podcast.identifier;
    for (LWShelfPodcast *podcast in self.stage.example.podcasts) if ([@[book, twin] containsObject:podcast.identifier]) podcast.bookID = @"shared";
    [self.stage.example announceChange];
    [self.stage wait:0.8];
    let last = [self bookAt:self.order.count - 1];
    let wanted = [self orderWith:book at:self.order.count - 1];
    [self letGoAt:[self carryFrom:[self lift:spine] by:CGRectGetMidX(last.place) - CGRectGetMidX(spine.place)]];
    XCTAssertEqualObjects(self.order, wanted);
    let next = [[LWShelfSorting alloc] initWithDefaults:self.defaults];
    XCTAssertEqualObjects([[next sort:self.stage.example.podcasts] valueForKey:@"identifier"], wanted, @"after a restart");
}

- (void)testALateCoverLeavesTheBookInTheHand {
    let example = self.stage.example;
    example.withholdsCovers = YES;
    [self.stage close];
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:example dark:NO];
    self.stage.shelf.prefersNoMotion = NO;
    let sorting = [[LWShelfSorting alloc] initWithDefaults:self.defaults];
    sorting.kind = LWShelfOrderKindColor;
    self.stage.shelf.sorting = sorting;
    __block BOOL hasCovers = NO;
    sorting.colorOfBook = ^uint32_t(LWShelfPodcast *podcast) { return hasCovers && [podcast.identifier hasSuffix:@"1"] ? 0xc02020 : 0x2040c0; };
    [example announceChange];
    [self.stage wait:0.8];

    let order = self.order;
    let point = [self lift:[self bookAt:3]];
    example.withholdsCovers = NO;
    [example announceChange];
    hasCovers = YES;
    [self.stage wait:1];
    XCTAssertNotNil(self.carried);
    // Now news sort the books around it.
    [example announceChange];
    [self.stage wait:0.8];
    let place = [self bookAt:[self.order indexOfObject:order[3]]].place;
    [self letGoAt:[self carryFrom:point by:CGRectGetMidX(place) - self.carried.middle]];
    XCTAssertEqual(sorting.kind, LWShelfOrderKindColor);
    XCTAssertNotEqualObjects(self.order, order, @"The colors of the covers count afterwards");
    XCTAssertEqualObjects(self.order, [[sorting sort:self.stage.shelf.state.books] valueForKey:@"identifier"]);
}

- (void)testNewsLeaveTheBookInTheHand {
    let spine = [self bookAt:3];
    let point = [self carryFrom:[self lift:spine] by:300];
    let order = self.order;
    [self.stage.example announceChange];
    [self.stage wait:0.8];
    XCTAssertEqualObjects(self.order, order);
    XCTAssertEqual(self.carried.spine, spine);

    let others = [NSMutableArray<LWShelfPodcast *> new];
    for (LWShelfPodcast *podcast in self.stage.example.podcasts) if (![podcast.identifier isEqualToString:spine.podcast.identifier]) [others addObject:podcast];
    self.stage.example.podcasts = others;
    [self.stage.example announceChange];
    XCTAssertNil(self.carried);
    [self letGoAt:point];
    XCTAssertEqual(self.order.count, others.count);
}

- (void)testAFullRowScrollsAtItsEdge {
    [self standWithSubscriptions:20 width:1080];
    let row = self.stage.row;
    XCTAssertGreaterThan(row.overflow, 0);
    let spine = [self bookAt:1];
    let book = spine.podcast.identifier;
    let way = CGRectGetMaxX(row.room) - 10 - CGRectGetMidX(spine.place);
    let point = [self carryFrom:[self lift:spine] by:way];
    XCTAssertTrue([self.stage waitFor:^{ return (BOOL)(row.scroll == row.overflow); }]);
    [self letGoAt:point];
    XCTAssertGreaterThanOrEqual([self.order indexOfObject:book], self.order.count - 2);
}

// MARK: - Over the player

/// Puts an empty player at the right edge and carries a book until its middle is over it.
- (NSPoint)carryToPlayer:(LWBookSpineView *)spine {
    let shelf = self.stage.shelf;
    [shelf setPlayer:NSView.new width:120];
    [self.stage waitFor:^{ return (BOOL)!shelf.isGliding; }];
    [self.stage wait:0.3];
    return [self carryFrom:[self lift:spine] by:NSWidth(shelf.bounds) - 60 - CGRectGetMidX(spine.place)];
}

- (NSArray<NSString *> *)requests { return self.stage.example.requests; }

- (void)testABookLetGoOverThePlayerPlaysItsLatestEpisode {
    let spine = [self bookAt:3];
    let book = spine.podcast.identifier;
    [self.stage.example addEpisodes:5 toPodcast:book];
    let order = self.order;
    let point = [self carryToPlayer:spine];
    let place = spine.place;
    XCTAssertEqualObjects(self.requests, @[]);
    [self letGoAt:point];
    let played = [NSString stringWithFormat:@"episode %lld", self.stage.example.episodes[book].firstObject.number];
    XCTAssertEqualObjects(self.requests, @[played]);
    XCTAssertEqualObjects(self.order, order);
    XCTAssertTrue(CGRectEqualToRect(spine.place, place));
    XCTAssertEqual(self.stage.shelf.sorting.kind, LWShelfOrderKindAlphabet);
    XCTAssertNil(self.stage.shelf.state.openBook);
}

- (void)testABookOnAirPlaysItsBroadcast {
    let spine = [self bookAt:3];
    [self.stage.example addEpisodes:5 toPodcast:spine.podcast.identifier];
    self.stage.example.podcasts[[[self.stage.example.podcasts valueForKey:@"identifier"] indexOfObject:spine.podcast.identifier]].broadcast = LWShelfBroadcastLive;
    [self.stage.example announceChange];
    [self letGoAt:[self carryToPlayer:spine]];
    XCTAssertEqualObjects(self.requests, @[[@"listen " stringByAppendingString:spine.podcast.identifier]]);
}

- (void)testWhatPlaysAlreadyGoesOn {
    let example = self.stage.example;
    let spine = [self bookAt:3];
    let book = spine.podcast.identifier;
    [example addEpisodes:5 toPodcast:book];
    example.listeningEpisode = example.episodes[book].firstObject.number;
    [self letGoAt:[self carryToPlayer:spine]];
    XCTAssertEqualObjects(self.requests, @[]);

    example.podcasts[[[example.podcasts valueForKey:@"identifier"] indexOfObject:book]].broadcast = LWShelfBroadcastLive;
    example.listeningEpisode = 0;
    example.listeningID = book;
    [example announceChange];
    [self letGoAt:[self carryToPlayer:spine]];
    XCTAssertEqualObjects(self.requests, @[]);
}

- (void)testABookWithoutAnythingToHearOnlyReturns {
    let order = self.order;
    [self letGoAt:[self carryToPlayer:[self bookAt:3]]];
    XCTAssertEqualObjects(self.requests, @[]);
    XCTAssertEqualObjects(self.order, order);
}

/// What the shelf told the player last, or `nil`.
- (NSNumber *(^)(void))watchPlayer {
    __block NSNumber *told;
    self.stage.shelf.willPlay = ^(BOOL plays) { told = @(plays); };
    return ^{ return told; };
}

- (void)testThePlayerKnowsWhetherItWouldPlay {
    let told = [self watchPlayer];
    let spine = [self bookAt:3];
    [self.stage.example addEpisodes:5 toPodcast:spine.podcast.identifier];
    let over = [self carryToPlayer:spine];
    XCTAssertEqualObjects(told(), @YES);
    [self.stage send:NSEventTypeLeftMouseDragged at:NSMakePoint(over.x - 300, over.y)];
    XCTAssertEqualObjects(told(), @NO, @"The book left the player");
    [self.stage send:NSEventTypeLeftMouseDragged at:over];
    XCTAssertEqualObjects(told(), @YES);
    [self press:@"\x1b" modifiers:0];
    XCTAssertEqualObjects(told(), @NO, @"Escape brings the book back");
    [self letGoAt:over];

    let again = [self carryToPlayer:spine];
    XCTAssertEqualObjects(told(), @YES);
    [self letGoAt:again];
    XCTAssertEqualObjects(told(), @NO, @"The book was let go");
}

- (void)testThePlayerHearsThatABroadcastEnded {
    let told = [self watchPlayer];
    let spine = [self bookAt:3];
    let podcast = self.stage.example.podcasts[[[self.stage.example.podcasts valueForKey:@"identifier"] indexOfObject:spine.podcast.identifier]];
    podcast.broadcast = LWShelfBroadcastLive;
    [self.stage.example announceChange];
    let point = [self carryToPlayer:spine];
    XCTAssertEqualObjects(told(), @YES);
    podcast.broadcast = LWShelfBroadcastNone;
    [self.stage.example announceChange];
    XCTAssertEqualObjects(told(), @NO);
    [self letGoAt:point];
}

- (void)testThePlayerKnowsThatThereIsNothingToHear {
    let told = [self watchPlayer];
    let point = [self carryToPlayer:[self bookAt:3]];
    XCTAssertEqualObjects(told(), @NO);
    [self letGoAt:point];
}

- (void)testEscapeOverThePlayerPlaysNothing {
    let spine = [self bookAt:3];
    [self.stage.example addEpisodes:5 toPodcast:spine.podcast.identifier];
    let point = [self carryToPlayer:spine];
    [self press:@"\x1b" modifiers:0];
    [self letGoAt:point];
    XCTAssertEqualObjects(self.requests, @[]);
}

// MARK: - Keyboard and VoiceOver

static NSString *Arrow(unichar key) { return [NSString stringWithCharacters:&key length:1]; }

- (void)pressArrow:(unichar)key { [self press:Arrow(key) modifiers:NSEventModifierFlagOption | NSEventModifierFlagCommand]; }

- (void)testKeysMoveTheFocusedBook {
    let spine = [self bookAt:3];
    let book = spine.podcast.identifier;
    let order = self.order;
    [self pressArrow:NSRightArrowFunctionKey];
    XCTAssertEqualObjects(self.order, order, @"Without a focused book nothing moves");

    [self.stage.window makeFirstResponder:spine.spine];
    let wanted = [self orderWith:book at:4];
    let seen = LWShelfSeenX(spine.layer);
    [self pressArrow:NSRightArrowFunctionKey];
    XCTAssertEqualObjects(self.order, wanted);
    XCTAssertEqual(self.stage.window.firstResponder, spine.spine);
    XCTAssertEqualWithAccuracy(LWShelfSeenX(spine.layer), seen, 15, @"It glides");
    XCTAssertEqualObjects([[LWShelfSorting alloc] initWithDefaults:self.defaults].ownOrder[@"left"], self.stage.shelf.sorting.ownOrder[@"left"]);
    XCTAssertTrue([self.stage.shelf.sorting.ownOrder[@"left"] containsObject:book]);

    [self.stage wait:0.8];
    [self pressArrow:NSLeftArrowFunctionKey];
    XCTAssertEqualObjects(self.order, order);
}

- (void)testKeysMoveABookThroughBothGroupsUpToTheEnd {
    self.stage.shelf.prefersNoMotion = YES;
    let spine = [self bookAt:0];
    [self.stage.window makeFirstResponder:spine.spine];
    let sides = [NSMutableOrderedSet<NSNumber *> new];
    for (NSUInteger press = 0; press < self.order.count + 5; press++) {
        [self pressArrow:NSRightArrowFunctionKey];
        [self.stage waitFor:^{ return (BOOL)!self.stage.shelf.isGliding; }];
        [self.stage wait:0.1];
        [sides addObject:[self.stage.shelf.sorting sidesOfBooks:self.stage.shelf.state.books][spine.podcast.identifier]];
    }
    XCTAssertEqualObjects(self.order.lastObject, spine.podcast.identifier);
    XCTAssertEqualObjects(sides.array, (@[@(LWShelfSideLeft), @(LWShelfSideRight)]));
    XCTAssertFalse([self.stage.shelf canMoveBook:spine.podcast.identifier by:1]);
}

- (void)testVoiceOverMovesABookAndTellsWhereItStands {
    let spine = [self bookAt:3];
    let before = [self bookAt:1].podcast.name, first = NSLocalizedString(@"First book of the left group", nil);
    let actions = spine.spine.accessibilityCustomActions;
    XCTAssertEqualObjects([actions valueForKey:@"name"], (@[NSLocalizedString(@"Move Book to the Left", nil), NSLocalizedString(@"Move Book to the Right", nil)]));
    XCTAssertTrue(actions.firstObject.handler());
    XCTAssertEqualObjects(self.stage.announcements.lastObject, ([NSString stringWithFormat:NSLocalizedString(@"Behind %@, left group", nil), before]));
    for (NSUInteger step = 0; step < 2; step++) {
        [self.stage wait:0.8];
        XCTAssertTrue(actions.firstObject.handler());
    }
    XCTAssertEqualObjects(self.stage.announcements.lastObject, first);
    [self.stage wait:0.8];
    XCTAssertFalse(actions.firstObject.handler(), @"There is no place left of the first one");
    let german = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:@"de" ofType:@"lproj"]];
    XCTAssertEqualObjects([german localizedStringForKey:@"Behind %@, left group" value:nil table:nil], @"Hinter %@, linke Gruppe");
}

// MARK: - Motion

- (void)testNothingJumpsWhilstABookIsCarried {
    let spine = [self bookAt:3];
    var point = [self lift:spine];
    let last = [NSMutableDictionary<NSString *, NSNumber *> new];
    for (NSUInteger step = 0; step < 60; step++) {
        point.x += 8;
        [self.stage send:NSEventTypeLeftMouseDragged at:point];
        [self.stage wait:0.008];
        for (LWBookSpineView *other in self.stage.bookSpines) {
            if (other == spine) continue;
            let layer = other.layer.presentationLayer;
            let place = layer.position.x;
            let before = last[other.podcast.identifier];
            if (before) XCTAssertLessThan(fabs(place - before.doubleValue), 30, @"%@", other.podcast.name);
            last[other.podcast.identifier] = @(place);
        }
    }
    [self letGoAt:point];
}

- (void)testWithReducedMotionEverythingStandsAtOnce {
    self.stage.shelf.prefersNoMotion = YES;
    let spine = [self bookAt:3];
    let way = CGRectGetMidX([self bookAt:5].place) - CGRectGetMidX(spine.place);
    let point = [self carryFrom:[self lift:spine] by:way];
    for (LWBookSpineView *other in self.stage.bookSpines) XCTAssertFalse(LWShelfMoves(other.layer));
    XCTAssertFalse(LWShelfMoves(self.carried.layer));
    [self.stage send:NSEventTypeLeftMouseUp at:point];
    XCTAssertNil(self.carried);
    XCTAssertFalse(LWShelfMoves(spine.layer));
}

@end
