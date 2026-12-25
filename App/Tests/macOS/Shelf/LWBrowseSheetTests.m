//
//  LWBrowseSheetTests.m
//  Browse as a list and as a grid, and the way from one to the other.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <QuartzCore/QuartzCore.h>
#import <XCTest/XCTest.h>
#import "LWAppLanguage.h"
#import "LWBrowseSheet.h"
#import "LWChoiceControl.h"
#import "LWConstants.h"
#import "LWPillButton.h"
#import "LWPodcastGrid.h"
#import "LWPodcastRow.h"
#import "LWPodcastTile.h"
#import "LWShelfStage.h"
#import "Macros.h"
#import "NSUserDefaults+Playable.h"

static const NSInteger kList = 0, kGrid = 1;

static NSString *Key(unichar key) { return [NSString stringWithCharacters:&key length:1]; }

@interface LWBrowseSheetTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
/// The orders and, right of them, the switch.
@property (nonatomic, readonly) LWChoiceControl *orders, *views;
/// The list or the grid, whichever is seen.
@property (nonatomic, readonly) LWPodcastGrid *seen;
@property (nonatomic, readonly) NSArray<LWPodcastCell *> *cells;
@end

@implementation LWBrowseSheetTests

- (void)tearDown {
    [self.stage close];
    self.stage = nil;
    [LWAppLanguage useLanguages:@[NSBundle.mainBundle.preferredLocalizations.firstObject] inBundle:NSBundle.mainBundle];
}

- (void)openWithSubscriptions:(NSUInteger)count others:(NSUInteger)others width:(CGFloat)width { [self openWithSubscriptions:count others:others width:width dark:NO]; }

- (void)openWithSubscriptions:(NSUInteger)count others:(NSUInteger)others width:(CGFloat)width dark:(BOOL)isDark {
    let example = [LWShelfExample exampleWithSubscriptions:count others:others];
    example.obeys = YES;
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(width, width > 1100 ? 900 : 680) example:example dark:isDark];
    self.stage.shelf.prefersNoMotion = YES;
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage wait:0.5];
}

- (LWChoiceControl *)orders { return [self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject; }
- (LWChoiceControl *)views { return [self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].lastObject; }
- (LWPodcastGrid *)seen { return [self.stage viewsOfClass:LWPodcastGrid.class in:self.stage.sheet].firstObject; }
- (NSArray<LWPodcastCell *> *)cells { return [self.stage viewsOfClass:LWPodcastCell.class in:self.stage.sheet]; }

- (void)show:(NSInteger)view { [self.views.subviews[(NSUInteger)view] accessibilityPerformPress]; }

- (void)scrollTo:(CGFloat)top {
    [self.seen.contentView scrollToPoint:NSMakePoint(0, top)];
    [self.seen reflectScrolledClipView:self.seen.contentView];
}

/// The cells that are not cut off at the upper edge.
- (NSArray<LWPodcastCell *> *)cellsInSight {
    let top = NSMinY(self.seen.contentView.bounds);
    return [self.cells filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWPodcastCell *cell, NSDictionary *bindings) { return NSMinY(cell.frame) >= top - 1; }]];
}

- (NSRect)frameOf:(NSView *)view { return [view convertRect:view.bounds toView:self.stage.sheet]; }

- (LWPodcastCell *)focusedCell {
    NSView *owner = (NSView *)self.stage.window.firstResponder;
    while (owner && ![owner isKindOfClass:LWPodcastCell.class]) owner = [owner isKindOfClass:NSView.class] ? owner.superview : nil;
    return (LWPodcastCell *)owner;
}

// MARK: - The switch

- (void)testTheListComesFirstAndTheChoiceIsRemembered {
    [self openWithSubscriptions:3 others:9 width:1480];
    XCTAssertEqual(self.views.chosenIndex, kList);
    XCTAssertEqual(self.cells.firstObject.class, LWPodcastRow.class);

    [self show:kGrid];
    XCTAssertEqual(self.views.chosenIndex, kGrid);
    XCTAssertEqual(self.cells.firstObject.class, LWPodcastTile.class);
    XCTAssertTrue(self.stage.defaults.browsesInGrid);

    [self.stage.shelf togglePage:LWShelfPageToday];
    [self.stage wait:0.3];
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage wait:0.3];
    XCTAssertEqual(self.views.chosenIndex, kGrid);
    XCTAssertEqual(self.cells.firstObject.class, LWPodcastTile.class);
    [self show:kList];
    XCTAssertFalse(self.stage.defaults.browsesInGrid);
    XCTAssertEqual(self.cells.firstObject.class, LWPodcastRow.class);
}

- (void)testTheSwitchStandsAtTheRightEndOfTheOrders {
    for (NSNumber *width in @[@1480, @1080]) {
        [self openWithSubscriptions:3 others:9 width:width.doubleValue];
        let orders = [self frameOf:self.orders], views = [self frameOf:self.views];
        XCTAssertEqual(NSMinY(views), NSMinY(orders));
        XCTAssertEqual(NSHeight(views), NSHeight(orders));
        XCTAssertEqual(NSMaxX(views) - LWChoiceReach, NSWidth(self.stage.sheet.bounds) - LWSpineSheetMargin);
        XCTAssertLessThan(NSMaxX([self frameOf:self.orders.subviews.lastObject]), NSMinX(views));
        [self tearDown];
    }
}

- (void)testVoiceOverReadsTheSwitch {
    [self openWithSubscriptions:3 others:9 width:1480];
    XCTAssertEqualObjects(self.views.accessibilityLabel, NSLocalizedString(@"View", nil));
    XCTAssertEqualObjects([self.views.subviews valueForKey:@"accessibilityLabel"], (@[NSLocalizedString(@"List", nil), NSLocalizedString(@"Grid", nil)]));
    [self show:kGrid];
    XCTAssertEqualObjects([self.views.subviews valueForKey:@"accessibilityValue"], (@[@NO, @YES]));
    let elements = self.stage.elements;
    XCTAssertLessThan([elements indexOfObject:(id)self.orders], [elements indexOfObject:(id)self.views]);
    XCTAssertLessThan([elements indexOfObject:(id)self.views], [elements indexOfObject:(id)self.cells.firstObject.hotspot]);
}

// MARK: - The grid

- (void)testTheGridFillsTheWidthWithSquareCovers {
    for (NSNumber *width in @[@1480, @1080]) {
        [self openWithSubscriptions:3 others:40 width:width.doubleValue];
        [self show:kGrid];
        let tiles = self.cells;
        let room = NSWidth(self.stage.sheet.bounds) - 2 * LWSpineSheetMargin;
        NSUInteger columns = 0;
        while (NSMinY(tiles[columns].frame) == NSMinY(tiles[0].frame)) columns++;
        let first = [self frameOf:tiles[0].cover], second = [self frameOf:tiles[1].cover], last = [self frameOf:tiles[columns - 1].cover];
        XCTAssertEqual(NSWidth(first), NSHeight(first));
        XCTAssertEqualWithAccuracy(NSMinX(first), LWSpineSheetMargin, 0.01);
        XCTAssertEqualWithAccuracy(NSMaxX(last), LWSpineSheetMargin + room, 0.01);
        let gap = NSMinX(second) - NSMaxX(first);
        XCTAssertEqualWithAccuracy(columns * NSWidth(first) + (columns - 1) * gap, room, 0.01, @"Every gap is the same");
        XCTAssertGreaterThan((columns + 1) * 160 + columns * gap, room, @"Another column would not fit");
        [self tearDown];
    }
}

- (void)testAWiderWindowAsksForSharperCovers {
    [self openWithSubscriptions:3 others:40 width:1080];
    [self show:kGrid];
    [self.stage wait:0.5];
    let edge = NSWidth(self.cells.firstObject.cover.frame);
    [self.stage.window setContentSize:NSMakeSize(1480, 900)];
    [self.stage wait:0.5];
    XCTAssertGreaterThan(NSWidth(self.cells.firstObject.cover.frame), edge);
    for (LWPodcastCell *cell in self.cells) {
        XCTAssertEqualObjects(self.stage.example.coverEdges[cell.podcast.identifier], @(NSWidth(cell.cover.frame)), @"%@", cell.podcast.name);
    }
}

- (void)testATileTellsWhatIsKnownAndSubscribesInPlace {
    [self openWithSubscriptions:3 others:9 width:1480];
    [self show:kGrid];
    let tiles = self.cells;
    XCTAssertEqual(tiles.count, 12);
    for (LWPodcastTile *tile in tiles) {
        let texts = [[self.stage viewsOfClass:NSTextField.class in:tile] valueForKey:@"stringValue"];
        XCTAssertEqualObjects(texts[0], tile.podcast.name);
        XCTAssertTrue([texts[1] length] > 0 && ![texts[1] containsString:@","], @"%@", texts);
        XCTAssertEqual(tile.subscribe.isChosen, tile.podcast.isSubscribed);
        XCTAssertEqualObjects(NSStringFromPoint(tile.subscribe.frame.origin), NSStringFromPoint(((LWPodcastTile *)tiles[0]).subscribe.frame.origin));
    }

    LWPodcastTile *tile = (LWPodcastTile *)tiles.lastObject;
    let identifiers = [tiles valueForKeyPath:@"podcast.identifier"];
    let place = tile.subscribe.frame.origin;
    [tile.subscribe accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, [@"subscribe " stringByAppendingString:tile.podcast.identifier]);
    XCTAssertTrue(tile.subscribe.isChosen);
    XCTAssertEqualObjects(NSStringFromPoint(tile.subscribe.frame.origin), NSStringFromPoint(place));
    XCTAssertEqualObjects([self.cells valueForKeyPath:@"podcast.identifier"], identifiers);
    XCTAssertTrue([tile.subscribe.accessibilityLabel containsString:tile.podcast.name]);
}

- (void)testATileDoesWhatARowDoes {
    [self openWithSubscriptions:3 others:9 width:1480];
    [self show:kGrid];
    LWPodcastTile *other = nil;
    for (LWPodcastTile *tile in self.cells) if (!tile.podcast.isSubscribed) other = tile;
    [self.stage.window makeFirstResponder:other.hotspot];
    [self.stage press:@"\r" modifiers:0];
    XCTAssertTrue(other.podcast.isSubscribed, @"Return subscribes");
    let identifier = other.podcast.identifier;
    [other.hotspot accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.shelf.state.openBook.identifier, identifier);
}

- (void)testTheArrowsWalkInBothDirections {
    [self openWithSubscriptions:3 others:40 width:1480];
    [self show:kGrid];
    let tiles = self.cells;
    NSUInteger columns = 0;
    while (NSMinY(tiles[columns].frame) == NSMinY(tiles[0].frame)) columns++;
    [self.stage.window makeFirstResponder:tiles[0].hotspot];
    [self.stage press:Key(NSRightArrowFunctionKey) modifiers:0];
    XCTAssertEqual(self.stage.window.firstResponder, tiles[1].hotspot);
    [self.stage press:Key(NSDownArrowFunctionKey) modifiers:0];
    XCTAssertEqual(self.stage.window.firstResponder, tiles[columns + 1].hotspot);
    [self.stage press:Key(NSLeftArrowFunctionKey) modifiers:0];
    XCTAssertEqual(self.stage.window.firstResponder, tiles[columns].hotspot);
    [self.stage press:Key(NSUpArrowFunctionKey) modifiers:0];
    XCTAssertEqual(self.stage.window.firstResponder, tiles[0].hotspot);
}

// MARK: - From one to the other

- (void)testOrderAndPlaceSurviveTheSwitch {
    [self openWithSubscriptions:20 others:480 width:1480];
    self.orders.choose(1);
    NSArray<NSString *> *order = [self.seen.podcasts valueForKey:@"identifier"];
    [self scrollTo:7 * LWPodcastRowHeight * 11];
    let top = self.cellsInSight.firstObject.podcast.identifier;

    [self show:kGrid];
    XCTAssertEqualObjects([self.seen.podcasts valueForKey:@"identifier"], order);
    let columns = [self.cellsInSight.firstObject.podcast.identifier isEqualToString:top] ? 1 : 5;
    NSArray<NSString *> *row = [[self.cellsInSight subarrayWithRange:NSMakeRange(0, columns)] valueForKeyPath:@"podcast.identifier"];
    XCTAssertTrue([row containsObject:top], @"%@ is not in the first row", top);

    // The way back leads to the same podcast, not to the first one of its row in the grid.
    [self show:kList];
    XCTAssertEqualObjects(self.cellsInSight.firstObject.podcast.identifier, top);
    XCTAssertEqual(self.orders.chosenIndex, 1);

    // Whoever scrolls in between stays where they scrolled to.
    [self show:kGrid];
    [self scrollTo:0];
    [self show:kList];
    XCTAssertEqualObjects(self.cellsInSight.firstObject.podcast.identifier, order.firstObject);
}

- (void)testTheFocusSurvivesTheSwitch {
    [self openWithSubscriptions:3 others:97 width:1480];
    LWPodcastRow *row = (LWPodcastRow *)self.cells[4];
    let identifier = row.podcast.identifier;
    [self.stage.window makeFirstResponder:row.hotspot];
    [self show:kGrid];
    XCTAssertEqual(self.focusedCell.class, LWPodcastTile.class);
    XCTAssertEqualObjects(self.focusedCell.podcast.identifier, identifier);
    XCTAssertEqual(self.stage.window.firstResponder, self.focusedCell.hotspot);

    // The button stays the button, and a podcast far away stays the one.
    [self.stage.window makeFirstResponder:((LWPodcastTile *)self.focusedCell).subscribe];
    [self scrollTo:3000];
    [self show:kList];
    XCTAssertEqualObjects(self.focusedCell.podcast.identifier, identifier);
    XCTAssertEqual(self.stage.window.firstResponder, ((LWPodcastRow *)self.focusedCell).subscribe);
    XCTAssertGreaterThan(NSMinY(self.seen.contentView.bounds), 2000, @"The page stays where it was");

    [self.stage.window makeFirstResponder:self.views.subviews[kGrid]];
    [self.stage press:@" " modifiers:0];
    XCTAssertEqual(self.views.chosenIndex, kGrid);
    XCTAssertEqual(self.stage.window.firstResponder, self.views.subviews[kGrid]);
}

- (void)testTheSwitchDissolvesWithAndWithoutMotion {
    [self openWithSubscriptions:3 others:97 width:1480];
    for (NSNumber *isStill in @[@NO, @YES]) {
        self.stage.shelf.prefersNoMotion = isStill.boolValue;
        [self show:self.views.chosenIndex == kList ? kGrid : kList];
        XCTAssertEqual(self.stage.sheet.layer.animationKeys.count, 1);
        for (NSString *key in self.stage.sheet.layer.animationKeys) {
            CAAnimation *animation = [self.stage.sheet.layer animationForKey:key];
            XCTAssertEqualObjects(animation.class, CATransition.class, @"Nothing changes its place");
            XCTAssertLessThanOrEqual(animation.duration, 0.3);
            XCTAssertTrue(animation.isRemovedOnCompletion);
        }
    }
}

// MARK: - For the eye

/// `TEST_RUNNER_SHELF_PICTURES=1 Scripts/run-tests.sh LWBrowseSheetTests/testPictures`
- (void)testPictures {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");

    for (NSString *language in @[@"en", @"de"]) for (NSNumber *width in @[@1480, @1080]) for (NSNumber *isDark in @[@NO, @YES]) {
        [LWAppLanguage useLanguages:@[language] inBundle:NSBundle.mainBundle];
        [self openWithSubscriptions:12 others:60 width:width.doubleValue dark:isDark.boolValue];
        for (NSNumber *view in @[@(kList), @(kGrid)]) {
            [self show:view.integerValue];
            [self.stage wait:0.8];
            [self.stage keep:[NSString stringWithFormat:@"browse-%@-%@-%@-%@", view.integerValue == kGrid ? @"grid" : @"list", width, language, isDark.boolValue ? @"dark" : @"light"]];
        }
        [self tearDown];
    }
}

// MARK: - Many podcasts

- (void)testBothViewsKeepOnlyWhatIsSeenOfFiveHundred {
    [self openWithSubscriptions:20 others:480 width:1480];
    for (NSNumber *view in @[@(kList), @(kGrid)]) {
        [self show:view.integerValue];
        [self scrollTo:0];
        let end = NSHeight(self.seen.documentView.frame) - NSHeight(self.seen.contentView.bounds);
        for (NSInteger i = 1; i <= 100; i++) [self scrollTo:end * i / 100];
        XCTAssertLessThan(self.seen.documentView.subviews.count, 45);
        XCTAssertTrue([[self.cells valueForKeyPath:@"podcast.identifier"] containsObject:self.seen.podcasts.lastObject.identifier]);
    }
}

@end
