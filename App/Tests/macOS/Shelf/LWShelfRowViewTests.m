//
//  LWShelfRowViewTests.m
//  The books as they stand, lean, glide and scroll in a window that nobody sees.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "LWShelfRow.h"
#import "LWShelfStage.h"
#import "Macros.h"
#import "NSView+ShelfOrder.h"

@interface LWShelfRowViewTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@end

@implementation LWShelfRowViewTests

- (void)tearDown { [self.stage close]; }

- (void)openWith:(NSUInteger)count size:(CGSize)size {
    [self.stage close];
    self.stage = [[LWShelfStage alloc] initWithSize:size subscriptions:count dark:NO];
    self.stage.shelf.prefersNoMotion = NO;
}

- (void)openWith:(NSUInteger)count { [self openWith:count size:CGSizeMake(1480, 900)]; }

- (BOOL)waitFor:(BOOL (^)(void))condition {
    for (NSUInteger i = 0; i < 300 && !condition(); i++) [self.stage wait:0.01];
    return condition();
}

- (NSArray<LWBookSpineView *> *)leaning {
    return [self.stage.bookSpines filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWBookSpineView *spine, NSDictionary *bindings) { return spine.frameCenterRotation != 0; }]];
}

/// What a click at a point of a spine meets. The point counts from its upper left corner, as if it stood upright.
- (NSView *)metAt:(NSPoint)point of:(NSView *)spine {
    return [self.stage.shelf.superview hitTest:[spine convertPoint:point toView:self.stage.shelf.superview]];
}

- (void)change:(NSString *)identifier with:(void (^)(LWShelfPodcast *podcast))change {
    for (LWShelfPodcast *podcast in self.stage.example.podcasts) if ([podcast.identifier isEqualToString:identifier]) change(podcast);
    [self.stage.example announceChange];
}

// MARK: - At rest

- (void)testEveryBookKeepsItsWidth {
    let widths = [NSMutableDictionary<NSString *, NSNumber *> new];
    for (NSNumber *count in @[@2, @20]) for (NSNumber *width in @[@1080, @1480]) {
        [self openWith:count.unsignedIntegerValue size:CGSizeMake(width.doubleValue, 680)];
        for (LWBookSpineView *spine in self.stage.bookSpines) {
            let identifier = spine.podcast.identifier;
            XCTAssertEqual(NSWidth(spine.bounds), [LWShelfRow widthOfBook:identifier]);
            if (widths[identifier]) XCTAssertEqual(NSWidth(spine.bounds), widths[identifier].doubleValue);
            widths[identifier] = @(NSWidth(spine.bounds));
        }
    }
}

/// A podcast is found by its registration, but its book follows from its feed, and the width belongs to the book.
- (void)testTheWidthFollowsTheBookAndNotTheRegistration {
    [self openWith:9];
    NSString *book = @"917393e3-1b1e-5cef-ace4-edaa54e1f810";
    XCTAssertNotEqual([LWShelfRow widthOfBook:book], [LWShelfRow widthOfBook:@"p5"]);
    [self change:@"p5" with:^(LWShelfPodcast *podcast) { podcast.bookID = book; }];
    [self.stage wait:1.5];

    let spine = [self.stage spineOf:@"p5"];
    XCTAssertEqual(NSWidth(spine.bounds), [LWShelfRow widthOfBook:book]);
    XCTAssertEqual(CGRectGetWidth(spine.shade.superlayer.bounds), [LWShelfRow widthOfBook:book]);
    XCTAssertEqual([LWShelfPictures sizeOfPicture:spine.picture scale:self.stage.window.backingScaleFactor].width, [LWShelfRow widthOfBook:book]);
}

- (void)testTheInnermostBookOfEachGroupLeansAndIsMetWhereItIsSeen {
    [self openWith:9];
    let leaning = self.leaning;
    XCTAssertEqual(leaning.count, 2U);
    XCTAssertLessThan(leaning.firstObject.frameCenterRotation, 0);
    XCTAssertGreaterThan(leaning.lastObject.frameCenterRotation, 0);

    for (LWBookSpineView *spine in leaning) {
        let width = NSWidth(spine.bounds), height = NSHeight(spine.bounds);
        for (NSNumber *x in @[@2, @(width - 2)]) for (NSNumber *y in @[@4, @(height / 2), @(height - 4)]) {
            XCTAssertEqual([self metAt:NSMakePoint(x.doubleValue, y.doubleValue) of:spine], spine.spine, @"%@ %@", x, y);
        }
        for (NSNumber *y in @[@4, @(height - 4)]) {
            let isBefore = spine.frameCenterRotation < 0;
            XCTAssertEqual([self metAt:NSMakePoint(isBefore ? width + 3 : -3, y.doubleValue) of:spine], self.stage.shelf, @"Beside it is the wall");
        }
        // What is drawn turns with what is clicked, and so do the frame of the focus and that of VoiceOver.
        let corner = [spine convertPoint:NSMakePoint(width, 0) toView:self.stage.shelf];
        let drawn = [spine.layer convertPoint:CGPointMake(width, 0) toLayer:self.stage.shelf.layer];
        XCTAssertEqualWithAccuracy(corner.x, drawn.x, 0.01);
        XCTAssertEqualWithAccuracy(corner.y, drawn.y, 0.01);
        let screen = [self.stage.window convertRectToScreen:[spine.spine convertRect:spine.spine.bounds toView:nil]];
        XCTAssertTrue(CGRectContainsRect(CGRectInset(screen, -1, -1), spine.spine.accessibilityFrame) && CGRectContainsRect(CGRectInset(spine.spine.accessibilityFrame, -1, -1), screen), @"%@ %@", NSStringFromRect(screen), NSStringFromRect(spine.spine.accessibilityFrame));
    }
}

- (void)testTheWindowMovesFromTheWallAndFromALeaningBook {
    [self openWith:9];
    [self.stage dragFrom:self.stage.freePoint];
    XCTAssertEqual(self.stage.drags.count, 1U);
    let spine = self.leaning.firstObject;
    [self.stage dragFrom:[spine convertPoint:NSMakePoint(NSMidX(spine.bounds), 20) toView:nil]];
    XCTAssertEqual(self.stage.drags.count, 2U);
}

// MARK: - Motion

- (void)testALeaningBookStandsUprightBeforeItComesOutAndLeansAgainAfterwards {
    [self openWith:9];
    let spine = self.leaning.firstObject;
    let angle = spine.frameCenterRotation;
    [self.stage.shelf toggleBook:spine.podcast.identifier];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    let layer = spine.layer.presentationLayer ?: spine.layer;
    XCTAssertEqualWithAccuracy([[layer valueForKeyPath:@"transform.rotation.z"] doubleValue], 0, 0.0005);
    XCTAssertEqual(spine.frameCenterRotation, 0);
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.firstObject.isStanding; }]);

    [self.stage.shelf toggleBook:spine.podcast.identifier];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
    XCTAssertTrue([self waitFor:^BOOL{ return spine.frameCenterRotation == angle && !self.stage.shelf.isGliding; }]);
}

- (void)testALeaningBookStandsUprightOnAir {
    [self openWith:9];
    let spine = self.leaning.lastObject;
    [self change:spine.podcast.identifier with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    XCTAssertTrue([self waitFor:^BOOL{ return spine.isForward && spine.frameCenterRotation == 0; }]);
}

/// From one frame to the next no book moves further than the fastest glide, also where a motion is replaced by another one.
- (void)testNothingJumps {
    [self openWith:14];
    let seen = [NSMutableDictionary<NSString *, NSNumber *> new];
    __block var last = CACurrentMediaTime();
    __block var fastest = 0.0;
    __block var frames = 0;
    let observer = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeWaiting, true, 3000000, ^(CFRunLoopObserverRef o, CFRunLoopActivity activity) {
        let now = CACurrentMediaTime();
        for (LWBookSpineView *spine in self.stage.bookSpines) {
            let place = [self.stage.row seenLeftOfSpine:spine];
            let before = seen[spine.podcast.identifier];
            // A pause of the test itself is no jump of a book.
            if (before) fastest = MAX(fastest, fabs(place - before.doubleValue) / MAX(1.0 / 60, now - last));
            seen[spine.podcast.identifier] = @(place);
        }
        last = now;
        frames++;
    });
    [self.stage.shelf togglePage:LWShelfPageToday];
    [self.stage wait:0.05];
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
    [self.stage wait:0.2];
    [self.stage.shelf togglePage:LWShelfPageToday];
    [self.stage wait:0.2];
    [self change:@"p6" with:^(LWShelfPodcast *podcast) { podcast.subscribed = NO; }];
    [self.stage wait:0.25];
    [self change:@"p7" with:^(LWShelfPodcast *podcast) { podcast.broadcast = LWShelfBroadcastLive; }];
    [self.stage wait:1.5];
    CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
    CFRelease(observer);
    XCTAssertGreaterThan(frames, 60);
    // 540 points in 0.6 seconds begin with about 3800 points per second. A jump would be many times that.
    XCTAssertLessThan(fastest, 6000);
}

- (void)testANewBookComesOutFromBehindItsNeighbors {
    [self openWith:9];
    [self change:@"p5" with:^(LWShelfPodcast *podcast) { podcast.subscribed = NO; }];
    XCTAssertTrue([self waitFor:^BOOL{ return ![self.stage spineOf:@"p5"] && !self.stage.shelf.isGliding; }]);
    [self change:@"p5" with:^(LWShelfPodcast *podcast) { podcast.subscribed = YES; }];
    XCTAssertTrue([self waitFor:^BOOL{ return [self.stage spineOf:@"p5"].superview && self.stage.shelf.isGliding; }]);

    let spine = [self.stage spineOf:@"p5"];
    for (LWBookSpineView *other in self.stage.bookSpines) if (other != spine) XCTAssertLessThan(spine.layer.zPosition, other.layer.zPosition);
    XCTAssertTrue([self waitFor:^BOOL{ return !self.stage.shelf.isGliding; }]);
    XCTAssertGreaterThan(spine.layer.zPosition, [self.stage spineOf:@"p4"].layer.zPosition);
}

- (void)testWithReducedMotionNothingGlides {
    [self openWith:9];
    self.stage.shelf.prefersNoMotion = YES;
    let spine = self.leaning.firstObject;
    [self.stage.shelf toggleBook:spine.podcast.identifier];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1; }]);
    XCTAssertTrue(self.stage.booksOutside.firstObject.isStanding);
    for (LWBookSpineView *each in self.stage.bookSpines) for (NSString *key in @[@"way", @"turn"]) XCTAssertNil([each.layer animationForKey:key]);
    [self.stage.shelf toggleBook:spine.podcast.identifier];
    [self.stage wait:0.2];
    XCTAssertNotEqual(spine.frameCenterRotation, 0);
    XCTAssertNil([spine.layer animationForKey:@"turn"]);
}

// MARK: - Scrolling

- (void)scrollBy:(int32_t)way at:(NSPoint)point {
    [self scroll:kCGScrollEventUnitPixel down:0 sideways:way at:point];
}

- (void)scroll:(CGScrollEventUnit)unit down:(int32_t)down sideways:(int32_t)sideways at:(NSPoint)point {
    let made = CGEventCreateScrollWheelEvent(NULL, unit, 2, down, sideways);
    let event = [NSEvent eventWithCGEvent:made];
    CFRelease(made);
    [[self.stage.shelf.superview hitTest:point] scrollWheel:event];
}

/// How far the row is seen to be scrolled, also whilst it glides.
- (CGFloat)seenScroll { return -LWShelfSeenX(self.stage.row.subviews.firstObject.layer); }

- (void)testScrollingDuringAGlideGoesOnFromWhatIsSeen {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let row = self.stage.row;
    let middle = NSMakePoint(CGRectGetMidX(row.room), 300);
    [row showBook:self.stage.bookSpines.lastObject.podcast.identifier animated:YES];
    XCTAssertEqual(row.scroll, row.overflow);
    XCTAssertTrue([self waitFor:^BOOL{ return self.seenScroll > 20; }]);
    XCTAssertLessThan(self.seenScroll, row.overflow - 40);

    // The end of a gesture brings no way and does not stop the glide.
    [self scrollBy:0 at:middle];
    XCTAssertEqual(row.scroll, row.overflow);

    let seen = self.seenScroll;
    [self scrollBy:-10 at:middle];
    XCTAssertEqualWithAccuracy(row.scroll, seen + 10, 5);
    // Two events of one frame add up, although nothing of the first one is seen yet.
    let first = row.scroll;
    [self scrollBy:-10 at:middle];
    XCTAssertEqualWithAccuracy(row.scroll, first + 10, 0.5);
    [self.stage wait:0.05];
    XCTAssertEqualWithAccuracy(self.seenScroll, row.scroll, 0.01);
}

/// A row that became shorter glides back from beyond its new end, and scrolling must not cut that short.
- (void)testScrollingWhilstTheRowGlidesBackFromBeyondItsEndDoesNotJump {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let row = self.stage.row;
    let middle = NSMakePoint(CGRectGetMidX(row.room), 300);
    [self scrollBy:-5000 at:middle];
    [self.stage wait:0.1];
    let before = row.overflow;
    [self change:@"p11" with:^(LWShelfPodcast *podcast) { podcast.subscribed = NO; }];
    XCTAssertTrue([self waitFor:^BOOL{ return row.overflow < before; }]);
    XCTAssertGreaterThan(row.overflow, 10);

    let seen = self.seenScroll;
    XCTAssertGreaterThan(seen, row.overflow + 10);
    [self scrollBy:2 at:middle];
    XCTAssertEqualWithAccuracy(row.scroll, row.overflow, 0.5);
    let glide = (CABasicAnimation *)[row.subviews.firstObject.layer animationForKey:@"glide"];
    XCTAssertEqualWithAccuracy(row.scroll - [glide.fromValue doubleValue], seen, 3, @"It goes on from where it is seen");
    [self.stage wait:0.8];
    XCTAssertEqualWithAccuracy(self.seenScroll, row.scroll, 0.01);
}

/// A wheel without fine steps tells of notches and not of points, whichever way it turns.
- (void)testANotchOfAWheelScrollsAWholeStep {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let row = self.stage.row;
    let middle = NSMakePoint(CGRectGetMidX(row.room), 300);
    [self scroll:kCGScrollEventUnitLine down:-1 sideways:0 at:middle];
    let step = row.scroll;
    XCTAssertGreaterThanOrEqual(step, 4);
    [self scroll:kCGScrollEventUnitLine down:0 sideways:-1 at:middle];
    XCTAssertEqualWithAccuracy(row.scroll, 2 * step, 0.5);
}

- (void)testARowThatDoesNotFitScrollsSideways {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let row = self.stage.row;
    XCTAssertGreaterThan(row.overflow, 0);
    XCTAssertEqual(row.scroll, 0);
    let last = self.stage.bookSpines.lastObject;
    XCTAssertGreaterThan(NSMaxX(last.place), CGRectGetMaxX(row.room));

    let middle = NSMakePoint(CGRectGetMidX(row.room), 300);
    [self scrollBy:-30 at:middle];
    XCTAssertEqualWithAccuracy(row.scroll, 30, 0.5);
    [self scrollBy:-5000 at:middle];
    XCTAssertEqual(row.scroll, row.overflow);
    XCTAssertLessThanOrEqual(NSMaxX(last.place), CGRectGetMaxX(row.room) + 0.5);
    // The first book is gone below the rail and the pages, and no click reaches it there.
    let first = self.stage.bookSpines.firstObject;
    XCTAssertLessThan(NSMinX(first.place), CGRectGetMinX(row.room));
    XCTAssertNotEqual([self metAt:NSMakePoint(2, 300) of:first], first.spine);
    [self scrollBy:5000 at:middle];
    XCTAssertEqual(row.scroll, 0);
}

- (void)testTheFocusBringsAHiddenBookIntoView {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let row = self.stage.row;
    let last = self.stage.bookSpines.lastObject, first = self.stage.bookSpines.firstObject;
    [self.stage.window makeFirstResponder:last.spine];
    XCTAssertLessThanOrEqual(NSMaxX(last.place), CGRectGetMaxX(row.room) + 0.5);
    [self.stage.window makeFirstResponder:first.spine];
    XCTAssertGreaterThanOrEqual(NSMinX(first.place), CGRectGetMinX(row.room) - 0.5);
}

/// The IDs of the books as VoiceOver and the tabulator key meet them.
- (NSArray<NSString *> *)booksInOrderOfTheFocus {
    let met = [NSMutableArray<NSString *> new];
    for (NSView *view in self.stage.shelf.shelfViewsInOrder) {
        if (![view.superview isKindOfClass:LWBookSpineView.class]) continue;
        let identifier = ((LWBookSpineView *)view.superview).podcast.identifier;
        if (![met.lastObject isEqualToString:identifier]) [met addObject:identifier];
    }
    return met;
}

- (void)testVoiceOverAndTheTabulatorMeetTheBooksFromLeftToRight {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let views = self.stage.shelf.shelfViewsInOrder;
    XCTAssertEqualObjects(self.booksInOrderOfTheFocus, [self.stage.shelf.state.books valueForKey:@"identifier"]);
    XCTAssertLessThan([views indexOfObject:self.stage.shelf.spines.firstObject], [views indexOfObject:self.stage.bookSpines.firstObject.spine], @"The pages come first");
}

- (void)testARenamedPodcastTakesItsNewPlaceInEveryOrderAndKeepsTheFocus {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let spine = [self.stage spineOf:@"p4"];
    [self.stage.window makeFirstResponder:spine.spine];
    let podcasts = [self.stage.example.podcasts mutableCopy];
    let renamed = [[LWShelfPodcast alloc] initWithIdentifier:@"p4" name:@"Zeitgeist"];
    renamed.subscribed = YES;
    podcasts[4] = renamed;
    self.stage.example.podcasts = podcasts;
    [self.stage.example announceChange];
    [self.stage wait:1.5];

    NSArray<NSString *> *expected = [self.stage.shelf.state.books valueForKey:@"identifier"];
    XCTAssertEqualObjects(expected.lastObject, @"p4");
    XCTAssertEqualObjects([self.stage.bookSpines valueForKeyPath:@"podcast.identifier"], expected);
    XCTAssertEqualObjects(self.booksInOrderOfTheFocus, expected);
    XCTAssertEqual(self.stage.window.firstResponder, spine.spine);
    XCTAssertEqual([self.stage spineOf:@"p4"], spine);
}

/// A row that is scrolled on whilst a front stands takes the front along.
- (void)testAnOpenFrontGoesAlongWithItsBook {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let row = self.stage.row;
    let identifier = self.stage.bookSpines[8].podcast.identifier;
    [self.stage.shelf toggleBook:identifier];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.firstObject.isStanding && !self.stage.shelf.isGliding; }]);
    let front = NSMidX(self.stage.booksOutside.firstObject.place), book = [row middleOfBook:identifier], before = row.scroll;
    [self scrollBy:before > 0 ? 20 : -20 at:NSMakePoint(CGRectGetMaxX(row.room) - 12, 300)];
    XCTAssertNotEqual(row.scroll, before);
    XCTAssertEqualWithAccuracy(NSMidX(self.stage.booksOutside.firstObject.place) - front, [row middleOfBook:identifier] - book, 0.5);
}

- (void)testAHiddenBookIsShownBeforeItComesOut {
    [self openWith:20 size:CGSizeMake(1080, 680)];
    let row = self.stage.row;
    let last = self.stage.bookSpines.lastObject;
    [self.stage.shelf toggleBook:last.podcast.identifier];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.firstObject.isStanding; }]);
    XCTAssertGreaterThan(row.scroll, 0);
    XCTAssertLessThanOrEqual(NSMaxX(last.place), CGRectGetMaxX(row.room) + 0.5);

    let place = self.stage.booksOutside.firstObject.place;
    XCTAssertTrue(CGRectContainsRect(CGRectInset(row.room, -0.5, 0), place));
}

@end
