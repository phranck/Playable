//
//  LWShelfLayoutTests.m
//  The widths of the blueprint, checked without a window.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfLayout.h"
#import "Macros.h"

@interface LWShelfLayoutTests : XCTestCase
@end

@implementation LWShelfLayoutTests

/// A layout at two pixels per point.
static LWShelfLayout *Layout(CGFloat width, CGFloat height, LWShelfPage page, CGFloat player, BOOL hasBooks) {
    return [[LWShelfLayout alloc] initWithSize:CGSizeMake(width, height) page:page playerWidth:player books:hasBooks scale:2];
}

- (void)testTheBooksGetTheRoomBetweenTheRails {
    let layout = Layout(1480, 900, LWShelfPageNone, LWShelfPlayerWidth, YES);

    XCTAssertTrue(CGRectEqualToRect(layout.books, CGRectMake(194, 6, 1162, 887)));
    XCTAssertEqual(CGRectGetMaxY(layout.books), CGRectGetMinY(layout.floor));
}

- (void)testAnOpenSheetLeavesRoomForABook {
    for (LWShelfPage page = LWShelfPageToday; page <= LWShelfPageSearch; page++) {
        XCTAssertGreaterThanOrEqual(Layout(1080, 680, page, LWShelfPlayerWidth, YES).books.size.width, 80);
    }
}

- (void)testEverythingStandsSideBySideWithoutGaps {
    for (NSNumber *page in @[@(LWShelfPageNone), @(LWShelfPageToday), @(LWShelfPageSettings), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse), @(LWShelfPageSearch)]) {
        for (NSNumber *width in @[@1080, @1199, @1200, @1359, @1360, @1480, @2560]) {
            let layout = Layout(width.doubleValue, 680, (LWShelfPage)page.integerValue, LWShelfPlayerWidth, YES);
            var x = 0.0;
            for (NSInteger p = LWShelfPageToday; p <= LWShelfPageSearch; p++) {
                let frame = [layout frameOfPage:p];
                XCTAssertEqual(frame.origin.x, x);
                x = CGRectGetMaxX(frame);
            }
            XCTAssertEqual(layout.leftRail.origin.x, x);
            XCTAssertEqual(layout.shelf.origin.x, CGRectGetMaxX(layout.leftRail));
            XCTAssertEqual(layout.rightRail.origin.x, CGRectGetMaxX(layout.shelf));
            XCTAssertEqual(layout.player.origin.x, CGRectGetMaxX(layout.rightRail));
            XCTAssertEqual(CGRectGetMaxX(layout.player), width.doubleValue);
        }
    }
}

- (void)testOpenSpinesHaveTheWidthsOfTheBlueprint {
    NSDictionary<NSNumber *, NSNumber *> *open = @{
        @(LWShelfPageToday): @540, @(LWShelfPageSettings): @862, @(LWShelfPageAllPodcasts): @826,
        @(LWShelfPageBrowse): @1138, @(LWShelfPageSearch): @758
    };
    [open enumerateKeysAndObjectsUsingBlock:^(NSNumber *page, NSNumber *width, BOOL *stop) {
        let layout = Layout(1480, 900, (LWShelfPage)page.integerValue, LWShelfPlayerWidth, YES);
        XCTAssertEqual([layout frameOfPage:(LWShelfPage)page.integerValue].size.width, width.doubleValue, @"page %@", page);
    }];
}

- (void)testClosedSpines {
    let layout = Layout(1480, 900, LWShelfPageNone, 0, YES);

    XCTAssertEqual([layout frameOfPage:LWShelfPageToday].size.width, 58);
    XCTAssertEqual([layout frameOfPage:LWShelfPageSettings].size.width, 0);
    XCTAssertEqual([layout frameOfPage:LWShelfPageAllPodcasts].size.width, 58);
    XCTAssertEqual([layout frameOfPage:LWShelfPageBrowse].size.width, 58);
    XCTAssertEqual([layout frameOfPage:LWShelfPageSearch].size.width, 0);
}

- (void)testBrowsingNeedsLessRoomInASmallerWindow {
    XCTAssertEqual([Layout(1359, 900, LWShelfPageBrowse, 0, YES) frameOfPage:LWShelfPageBrowse].size.width, 1026);
}

- (void)testWithoutBooksThereAreNoRails {
    let layout = Layout(1480, 900, LWShelfPageNone, LWShelfPlayerWidth, NO);

    XCTAssertTrue(CGRectIsEmpty(layout.leftRail));
    XCTAssertTrue(CGRectIsEmpty(layout.rightRail));
    XCTAssertEqual(layout.shelf.size.width, 1480 - 3 * 58 - 104);
}

- (void)testWithoutAPlayerTheRightRailIsMissing {
    let layout = Layout(1480, 900, LWShelfPageNone, 0, YES);

    XCTAssertEqual(layout.leftRail.size.width, 20);
    XCTAssertTrue(CGRectIsEmpty(layout.rightRail));
    XCTAssertEqual(CGRectGetMaxX(layout.shelf), 1480);
}

- (void)testTheFloorEndsWithTheWindow {
    let layout = Layout(1480, 900, LWShelfPageNone, 0, YES);

    XCTAssertEqual(layout.floor.size.height, 7);
    XCTAssertEqual(CGRectGetMaxY(layout.floor), 900);
}

- (void)testAFrontStandsInTheMiddleOfItsGapButBetweenTheRails {
    let layout = Layout(1480, 900, LWShelfPageNone, LWShelfPlayerWidth, YES);

    let middle = [layout frontAround:800];
    XCTAssertEqual(middle.origin.y, 4);
    XCTAssertTrue(CGSizeEqualToSize(middle.size, CGSizeMake(580, 892)));
    XCTAssertEqual(CGRectGetMidX(middle), 800);
    XCTAssertEqual(CGRectGetMinX([layout frontAround:220]), CGRectGetMaxX(layout.leftRail));
    XCTAssertEqual(CGRectGetMaxX([layout frontAround:1340]), CGRectGetMinX(layout.rightRail));
}

- (void)testWithoutPodcastsOfItsOwnTheShelfHasNoSpineForThem {
    LWShelfLayout *(^layout)(LWShelfPage) = ^(LWShelfPage page) {
        return [[LWShelfLayout alloc] initWithSize:CGSizeMake(1480, 900) page:page playerWidth:0 books:YES scale:2 hidesAllPodcasts:YES];
    };
    XCTAssertEqual([layout(LWShelfPageToday) frameOfPage:LWShelfPageAllPodcasts].size.width, 0);
    XCTAssertEqual([layout(LWShelfPageToday) frameOfPage:LWShelfPageBrowse].origin.x, LWShelfSpineWidth + 482);
    XCTAssertGreaterThan([layout(LWShelfPageAllPodcasts) frameOfPage:LWShelfPageAllPodcasts].size.width, LWShelfSpineWidth);
}

// MARK: - The second sheet

- (LWShelfLayout *)layoutOfWidth:(CGFloat)width player:(CGFloat)player {
    return Layout(width, 900, LWShelfPageNone, player, YES);
}

- (void)testAnEpisodeGetsRoomBesideTheFrontOrOverTheList {
    XCTAssertEqual([self layoutOfWidth:1480 player:104].episodePlace, LWShelfEpisodePlaceBeside);
    XCTAssertEqual([self layoutOfWidth:1360 player:104].episodePlace, LWShelfEpisodePlaceBeside);
    XCTAssertEqual([self layoutOfWidth:1359 player:104].episodePlace, LWShelfEpisodePlaceOverList);
    XCTAssertEqual([self layoutOfWidth:1200 player:104].episodePlace, LWShelfEpisodePlaceOverList);
    XCTAssertEqual([self layoutOfWidth:1199 player:104].episodePlace, LWShelfEpisodePlaceInsteadOfList);
    XCTAssertEqual([self layoutOfWidth:1080 player:104].episodePlace, LWShelfEpisodePlaceInsteadOfList);
}

- (void)testTheFrontMakesRoomSoThatTheWholeEpisodeStaysOnTheShelf {
    let list = CGRectMake(42, 260, 516, 600);
    for (NSNumber *width in @[@1480, @1360, @1280, @1200, @1080]) {
        for (NSNumber *player in @[@0, @104, @520]) {
            let layout = [self layoutOfWidth:width.doubleValue player:player.doubleValue];
            for (var middle = CGRectGetMinX(layout.shelf); middle <= CGRectGetMaxX(layout.shelf); middle += 40) {
                let front = [layout frontAround:middle withEpisode:YES];
                let episode = CGRectOffset([layout frameOfEpisodeOnFront:front.size list:list], front.origin.x, front.origin.y);
                XCTAssertLessThanOrEqual(CGRectGetMaxX(episode), MAX(CGRectGetMaxX(layout.shelf), CGRectGetMaxX(front)) + 0.5);
                XCTAssertGreaterThanOrEqual(CGRectGetMinX(front), CGRectGetMinX(layout.shelf));
            }
        }
    }
}

@end
