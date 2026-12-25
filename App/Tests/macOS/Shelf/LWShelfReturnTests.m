//
//  LWShelfReturnTests.m
//  A book that was opened from a page leads back to the same place on it.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <QuartzCore/QuartzCore.h>
#import <XCTest/XCTest.h>
#import "LWChoiceControl.h"
#import "LWLiveBars.h"
#import "LWLiveCard.h"
#import "LWPillButton.h"
#import "LWPodcastGrid.h"
#import "LWPodcastTile.h"
#import "LWSearchSheet.h"
#import "LWShelfStage.h"
#import "Macros.h"

/// Delivers its covers only on demand, once it was told to.
@interface LWSlowExample : LWShelfExample
@property (nonatomic, strong, nullable) NSMutableDictionary<NSString *, dispatch_block_t> *held;
@end

@implementation LWSlowExample

- (void)loadCoverOfPodcast:(NSString *)identifier drawnAt:(CGFloat)edge completion:(void (^)(id))completion {
    if (self.held) self.held[identifier] = ^{ [super loadCoverOfPodcast:identifier drawnAt:edge completion:completion]; };
    else [super loadCoverOfPodcast:identifier drawnAt:edge completion:completion];
}

@end

@interface LWShelfReturnTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@property (nonatomic, readonly) LWShelfView *shelf;
@property (nonatomic, readonly) LWShelfScrollView *scroll;
@end

@implementation LWShelfReturnTests

- (void)tearDown {
    [self.stage close];
    self.stage = nil;
}

- (void)openPage:(LWShelfPage)page { [self openPage:page subscriptions:60 height:900]; }

- (void)openPage:(LWShelfPage)page subscriptions:(NSUInteger)count height:(CGFloat)height {
    let example = [LWSlowExample exampleWithSubscriptions:count others:300];
    example.obeys = YES;
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, height) example:example dark:NO];
    self.shelf.prefersNoMotion = YES;
    [self.shelf togglePage:page];
    [self.stage wait:0.5];
}

- (LWShelfView *)shelf { return self.stage.shelf; }
- (LWShelfScrollView *)scroll { return [self.stage viewsOfClass:LWShelfScrollView.class in:self.stage.sheet].firstObject; }
- (CGFloat)top { return NSMinY(self.scroll.contentView.bounds); }

- (void)scrollTo:(CGFloat)top {
    [self.scroll.contentView scrollToPoint:NSMakePoint(0, top)];
    [self.scroll reflectScrolledClipView:self.scroll.contentView];
    [self.stage wait:0.2];
    XCTAssertEqual(self.top, top, @"The page is long enough for this test");
}

/// The first podcast that is seen as a whole.
- (LWPodcastCell *)cellInSight {
    let seen = self.scroll.contentView.bounds;
    for (LWPodcastCell *cell in [self.stage viewsOfClass:LWPodcastCell.class in:self.stage.sheet]) {
        if (cell.isHidden || cell.hotspot.isHidden) continue;
        if (NSMinY(cell.frame) >= NSMinY(seen) && NSMaxY(cell.frame) <= NSMaxY(seen)) return cell;
    }
    XCTFail(@"Nothing in sight");
    return nil;
}

- (NSString *)focusedPodcast {
    NSView *owner = (NSView *)self.stage.window.firstResponder;
    while ([owner isKindOfClass:NSView.class] && ![owner isKindOfClass:LWPodcastCell.class]) owner = owner.superview;
    return [owner isKindOfClass:LWPodcastCell.class] ? ((LWPodcastCell *)owner).podcast.identifier : nil;
}

/// Opens the podcast of a cell with the keyboard and waits for its front.
- (NSString *)openBookOf:(LWPodcastCell *)cell {
    let identifier = cell.podcast.identifier;
    [self.stage.window makeFirstResponder:cell.hotspot];
    [self.stage press:@" " modifiers:0];
    [self.stage wait:0.6];
    XCTAssertEqualObjects(self.shelf.state.openBook.identifier, identifier);
    XCTAssertTrue(self.stage.booksOutside.lastObject.isStanding);
    XCTAssertNil(self.stage.sheet);
    return identifier;
}

/// Everything a listener can do to close a book.
- (NSArray<dispatch_block_t> *)waysOfClosing {
    return @[
        ^{ [self.stage press:@"\x1b" modifiers:0]; },
        ^{ self.stage.booksOutside.lastObject.putBack(); },
        ^{ [self.stage clickAt:self.stage.freePoint]; }
    ];
}

// MARK: - The same place

- (void)testEveryWayOfClosingLeadsBackToTheSamePlaceInBrowse {
    [self openPage:LWShelfPageBrowse];
    [[self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].lastObject.subviews[1] accessibilityPerformPress];
    ((LWChoiceControl *)[self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject).choose(1);
    [self scrollTo:1234];
    NSArray<NSString *> *order = [((LWPodcastGrid *)self.scroll).podcasts valueForKey:@"identifier"];

    for (dispatch_block_t close in self.waysOfClosing) {
        let identifier = [self openBookOf:self.cellInSight];
        close();
        [self.stage wait:0.5];
        XCTAssertNil(self.shelf.state.openBook);
        XCTAssertEqual(self.shelf.state.openPage, LWShelfPageBrowse);
        XCTAssertEqual(self.top, 1234);
        XCTAssertEqualObjects([((LWPodcastGrid *)self.scroll).podcasts valueForKey:@"identifier"], order);
        XCTAssertEqual(self.cellInSight.class, LWPodcastTile.class, @"Still the grid");
        XCTAssertEqualObjects(self.focusedPodcast, identifier);
        XCTAssertEqual(self.shelf.openContent, self.stage.sheet);
        XCTAssertEqual(self.shelf.topmostLevel, self.shelf.spines[self.shelf.openSpineIndex]);
    }
}

- (void)testAllPodcastsKeepTheirFilterAndPlace {
    [self openPage:LWShelfPageAllPodcasts];
    for (NSUInteger i = 0; i < 60; i += 2) self.stage.example.podcasts[i].pinned = YES;
    LWChoiceControl *filter = [self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject;
    filter.choose(2);
    [self scrollTo:211];
    let identifier = [self openBookOf:self.cellInSight];
    [self.shelf goBack];
    [self.stage wait:0.5];
    XCTAssertEqual(self.shelf.state.openPage, LWShelfPageAllPodcasts);
    XCTAssertEqual(((LWChoiceControl *)[self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject).chosenIndex, 2);
    XCTAssertEqual(self.top, 211);
    XCTAssertEqualObjects(self.focusedPodcast, identifier);
}

- (void)testTodayKeepsItsPlaceAndRestsMeanwhile {
    [self openPage:LWShelfPageToday];
    for (LWShelfPodcast *podcast in [self.stage.example.podcasts subarrayWithRange:NSMakeRange(0, 12)]) podcast.broadcast = LWShelfBroadcastSoon;
    [self.stage.example announceChange];
    LWLiveCard *card = nil;
    for (LWLiveCard *each in [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet]) if (!LWShelfBroadcastIsAudible(each.podcast.broadcast)) card = each;
    XCTAssertNotNil(card, @"Somebody is about to begin");
    [self scrollTo:60];
    LWShelfSheetView *sheet = self.stage.sheet;
    let identifier = [self openBookOf:card];
    XCTAssertNil([sheet valueForKey:@"pulse"], @"Nothing ticks behind a book");
    [self.shelf goBack];
    [self.stage wait:0.5];
    XCTAssertEqual(self.stage.sheet, sheet);
    XCTAssertEqual(self.top, 60);
    XCTAssertEqualObjects(self.focusedPodcast, identifier);
    XCTAssertNotNil([sheet valueForKey:@"pulse"]);
}

- (void)testTheSearchKeepsItsTextItsHitsAndItsPlace {
    [self openPage:LWShelfPageSearch subscriptions:60 height:680];
    [(LWSearchSheet *)self.stage.sheet searchFor:@"podcast"];
    for (LWPillButton *pill in [self.stage viewsOfClass:LWPillButton.class in:self.stage.sheet]) {
        if ([pill.title isEqualToString:NSLocalizedString(@"Show more", nil)]) [pill accessibilityPerformPress];
    }
    [self scrollTo:300];
    let count = [self.stage viewsOfClass:LWPodcastCell.class in:self.stage.sheet].count;
    let identifier = [self openBookOf:self.cellInSight];
    [self.shelf goBack];
    [self.stage wait:0.5];
    XCTAssertEqualObjects(((LWSearchSheet *)self.stage.sheet).field.stringValue, @"podcast");
    XCTAssertEqual([self.stage viewsOfClass:LWPodcastCell.class in:self.stage.sheet].count, count);
    XCTAssertEqual(self.top, 300);
    XCTAssertEqualObjects(self.focusedPodcast, identifier);
}

- (void)testABookOpenedFromTheTextOfTheSearchLeadsBackToTheText {
    [self openPage:LWShelfPageSearch];
    [(LWSearchSheet *)self.stage.sheet searchFor:@"a"];
    XCTAssertTrue(self.shelf.isWriting);
    [self.stage.window.firstResponder doCommandBySelector:@selector(insertNewline:)];
    [self.stage wait:0.6];
    XCTAssertNotNil(self.shelf.state.openBook);
    [self.stage press:@"\x1b" modifiers:0];
    [self.stage wait:0.5];
    XCTAssertTrue(self.shelf.isWriting);
    XCTAssertEqualObjects(((LWSearchSheet *)self.stage.sheet).field.stringValue, @"a");
}

- (void)testNewsAndAnotherSizeBehindABookLeaveThePlace {
    [self openPage:LWShelfPageBrowse];
    [self scrollTo:1234];
    [self openBookOf:self.cellInSight];
    [self.stage.example announceChange];
    [self.stage.window setFrame:NSMakeRect(-9000, 0, 1480, 860) display:NO];
    [self.stage wait:0.2];
    [self.shelf goBack];
    [self.stage wait:0.5];
    XCTAssertEqual(self.top, 1234);
    XCTAssertEqual(NSHeight(self.stage.sheet.frame), NSHeight(self.shelf.bounds));
}

- (void)testACoverThatArrivesBehindABookIsThereOnTheWayBack {
    [self openPage:LWShelfPageBrowse];
    LWSlowExample *example = (LWSlowExample *)self.stage.example;
    example.held = NSMutableDictionary.new;
    [self scrollTo:3000];
    [self.stage wait:0.3];
    LWPodcastCell *cell = nil;
    // Every fourth podcast has no cover at all.
    for (LWPodcastCell *each in [self.stage viewsOfClass:LWPodcastCell.class in:self.stage.sheet]) {
        if (example.held[each.podcast.identifier] && [each.podcast.identifier substringFromIndex:1].integerValue % 4 != 3) cell = each;
    }
    XCTAssertNotNil(cell);
    XCTAssertNil(cell.cover.picture);
    [self openBookOf:self.cellInSight];
    example.held[cell.podcast.identifier]();
    [self.stage wait:0.1];
    [self.shelf goBack];
    [self.stage wait:0.5];
    XCTAssertEqual(cell.window, self.stage.window);
    XCTAssertNotNil(cell.cover.picture);
}

- (void)testSigningOutBehindABookLeavesThePageReachable {
    for (NSNumber *page in @[@(LWShelfPageBrowse), @(LWShelfPageAllPodcasts)]) {
        [self openPage:page.integerValue];
        [self openBookOf:self.cellInSight];
        for (LWShelfPodcast *podcast in self.stage.example.podcasts) podcast.subscribed = NO;
        [self.stage.example announceChange];
        [self.stage wait:0.3];
        XCTAssertNotNil(self.shelf.state.suggestions);
        [self.shelf goBack];
        [self.stage wait:0.5];
        XCTAssertNil(self.shelf.state.openBook);
        XCTAssertEqual(self.shelf.state.openPage, page.integerValue);
        XCTAssertGreaterThan(NSWidth(self.stage.sheet.frame), 400);
        [self.shelf goBack];
        [self.stage wait:0.5];
        XCTAssertEqual(self.shelf.state.openPage, LWShelfPageToday, @"The first start again");
        [self.stage close];
    }
}

- (void)testTheBarsOfTodaySwingAgainOnTheWayBack {
    [self openPage:LWShelfPageToday];
    self.shelf.prefersNoMotion = NO;
    self.stage.example.podcasts[5].broadcast = LWShelfBroadcastSoon;
    [self.stage.example announceChange];
    [self.stage wait:0.8];
    let moving = [self movingBars];
    XCTAssertGreaterThan(moving, 0U);
    LWLiveCard *soon = nil;
    for (LWLiveCard *card in [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet]) if (!LWShelfBroadcastIsAudible(card.podcast.broadcast)) soon = card;
    [self.stage.window makeFirstResponder:soon.hotspot];
    [self.stage press:@" " modifiers:0];
    [self.stage wait:1.5];
    XCTAssertNil(self.stage.sheet);
    [self.shelf goBack];
    [self.stage wait:1.5];
    XCTAssertEqual([self movingBars], moving);
}

/// How many cards show bars that really move.
- (NSUInteger)movingBars {
    NSUInteger count = 0;
    for (LWLiveCard *card in [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet]) {
        for (CALayer *layer in card.layer.sublayers) {
            if ([layer isKindOfClass:LWLiveBars.class] && [layer.sublayers.firstObject animationForKey:@"swing"]) count++;
        }
    }
    return count;
}

- (void)testLettersTypedRightAfterClosingReachTheSearch {
    for (NSNumber *duration in @[@0, @0.6]) {
        [self openPage:LWShelfPageSearch];
        [(LWSearchSheet *)self.stage.sheet searchFor:@"p"];
        self.shelf.prefersNoMotion = !duration.doubleValue;
        LWShelfSheetView *sheet = self.stage.sheet;
        [self.stage.window makeFirstResponder:self.cellInSight.hotspot];
        [self.stage press:@" " modifiers:0];
        // The first time the page waits already, the second time it still fades out.
        [self.stage wait:duration.doubleValue ? 0.1 : 0.6];
        XCTAssertNotNil(self.shelf.state.openBook);
        [self.stage press:@"\x1b" modifiers:0];
        [self.stage press:@"o" modifiers:0];
        [self.stage press:@"d" modifiers:0];
        [self.stage wait:1.5];
        XCTAssertEqual(self.stage.sheet, sheet);
        XCTAssertEqualObjects(((LWSearchSheet *)self.stage.sheet).field.stringValue, @"pod");
        XCTAssertTrue(self.shelf.isWriting, @"The next letter goes on");
        [self.stage close];
    }
}

// MARK: - Going elsewhere

- (void)testGoingElsewhereForgetsThePlace {
    [self openPage:LWShelfPageToday];
    for (dispatch_block_t leave in @[^{ [self.shelf togglePage:LWShelfPageToday]; }, ^{ [self.shelf toggleBook:self.shelf.state.books.lastObject.identifier]; }]) {
        __weak NSView *sheet;
        @autoreleasepool {
            [self.shelf togglePage:LWShelfPageBrowse];
            [self.stage wait:0.5];
            XCTAssertEqual(self.top, 0);
            [self scrollTo:1234];
            sheet = self.stage.sheet;
            [self openBookOf:self.cellInSight];
            XCTAssertNotNil(sheet);
            leave();
            [self.stage wait:0.6];
        }
        XCTAssertNil(sheet, @"Nothing of the page stays in memory");
        [self.shelf goBack];
        [self.stage wait:0.5];
        XCTAssertEqual(self.shelf.state.openPage, LWShelfPageNone);
    }
}

- (void)testAskingForThePageItselfOpensItAnew {
    [self openPage:LWShelfPageBrowse];
    [self scrollTo:1234];
    [self openBookOf:self.cellInSight];
    [self.shelf togglePage:LWShelfPageBrowse];
    [self.stage wait:0.5];
    XCTAssertEqual(self.top, 0);
}

- (void)testTypingBehindABookFromTheSearchBeginsANewSearch {
    [self openPage:LWShelfPageSearch];
    [(LWSearchSheet *)self.stage.sheet searchFor:@"a"];
    [self openBookOf:self.cellInSight];
    [self.stage press:@"b" modifiers:0];
    [self.stage wait:0.5];
    XCTAssertEqualObjects(((LWSearchSheet *)self.stage.sheet).field.stringValue, @"b");
}

- (void)testABookFromTheShelfClosesAsBefore {
    [self openPage:LWShelfPageBrowse];
    [self.shelf toggleBook:self.shelf.state.books.firstObject.identifier];
    [self.stage wait:0.6];
    [self.shelf goBack];
    [self.stage wait:0.5];
    XCTAssertEqual(self.shelf.state.openPage, LWShelfPageNone);
    XCTAssertNil(self.stage.sheet);
}

// MARK: - Motion

/// What is not in the shelf is not seen.
- (float)seenOpacityOf:(NSView *)view {
    var opacity = view.window ? 1.0F : 0;
    for (; view && view != self.shelf; view = view.superview) opacity *= (view.layer.presentationLayer ?: view.layer).opacity;
    return opacity;
}

- (void)testTurningBackInMidMotionGoesOnFromWhatIsSeen {
    [self openPage:LWShelfPageBrowse];
    self.shelf.prefersNoMotion = NO;
    [self scrollTo:1234];
    LWShelfSheetView *sheet = self.stage.sheet;
    [self.stage.window makeFirstResponder:self.cellInSight.hotspot];
    [self.stage press:@" " modifiers:0];
    let limit = [NSDate dateWithTimeIntervalSinceNow:3];
    while ([self seenOpacityOf:sheet] > 0.8F && limit.timeIntervalSinceNow > 0) [self.stage wait:0.01];
    let before = [self seenOpacityOf:sheet];
    XCTAssertGreaterThan(before, 0.05F);

    [self.stage press:@"\x1b" modifiers:0];
    var least = before;
    for (NSUInteger i = 0; i < 60; i++) {
        [self.stage wait:0.01];
        XCTAssertEqual(self.top, 1234);
        if (self.shelf.state.openPage == LWShelfPageBrowse && self.shelf.openContent) least = MIN(least, [self seenOpacityOf:sheet]);
    }
    XCTAssertGreaterThan(least, 0, @"It never starts again from nothing");
    [self.stage wait:0.6];
    XCTAssertEqual(self.stage.sheet, sheet);
    XCTAssertEqual([self seenOpacityOf:sheet], 1);
}

- (void)testTheWayBackGlidesWithoutAJump {
    [self openPage:LWShelfPageBrowse];
    [self scrollTo:1234];
    LWShelfSheetView *sheet = self.stage.sheet;
    [self openBookOf:self.cellInSight];
    self.shelf.prefersNoMotion = NO;
    let requests = self.stage.example.coverRequests.copy;
    [self.shelf goBack];
    var last = 0.0F;
    for (NSUInteger i = 0; i < 80; i++) {
        [self.stage wait:0.01];
        if (self.stage.sheet != sheet) continue;
        XCTAssertEqual(self.top, 1234);
        let seen = [self seenOpacityOf:sheet];
        XCTAssertGreaterThanOrEqual(seen, last - 0.001F);
        last = seen;
    }
    [self.stage wait:0.6];
    XCTAssertEqual(self.stage.sheet, sheet);
    XCTAssertEqual([self seenOpacityOf:sheet], 1);
    XCTAssertEqualObjects(self.stage.example.coverRequests, requests, @"No cover loads again");
}

- (void)testWithReducedMotionNothingMovesOnTheWayBack {
    [self openPage:LWShelfPageBrowse];
    [self scrollTo:1234];
    LWShelfSheetView *sheet = self.stage.sheet;
    [self openBookOf:self.cellInSight];
    [self.shelf goBack];
    let limit = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!sheet.window && limit.timeIntervalSinceNow > 0) [self.stage wait:0.005];
    XCTAssertEqual(self.top, 1234);
    for (NSView *view = sheet; view != self.shelf; view = view.superview) {
        XCTAssertEqual(view.layer.opacity, 1);
        for (NSString *key in @[@"fade", @"glide"]) XCTAssertNil([view.layer animationForKey:key]);
    }
    XCTAssertNotNil([self.shelf.layer animationForKey:kCATransition], @"The whole picture dissolves");
}

@end
