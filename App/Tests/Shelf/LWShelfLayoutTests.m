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

/// Books of which the first ones are wide.
static NSArray<NSNumber *> *Books(NSUInteger count, NSUInteger wide) {
    let books = [NSMutableArray<NSNumber *> array];
    for (NSUInteger i = 0; i < count; i++) [books addObject:@(i < wide)];
    return books;
}

/// A layout at two pixels per point.
static LWShelfLayout *Layout(CGFloat width, CGFloat height, LWShelfPage page, CGFloat player, NSArray<NSNumber *> *books) {
    return [[LWShelfLayout alloc] initWithSize:CGSizeMake(width, height) page:page playerWidth:player wide:books scale:2];
}

- (void)testTheExampleOfTheBlueprint {
    let layout = Layout(1480, 900, LWShelfPageNone, LWShelfPlayerWidth, Books(16, 3));

    XCTAssertEqual(layout.shelf.size.width, 1162);
    XCTAssertEqualWithAccuracy([layout frameOfBookAtIndex:0].size.width, 134.3, 0.51);
    XCTAssertEqualWithAccuracy([layout frameOfBookAtIndex:15].size.width, 58.4, 0.51);
}

- (void)testEverythingStandsSideBySideWithoutGaps {
    for (NSNumber *page in @[@(LWShelfPageNone), @(LWShelfPageToday), @(LWShelfPageSettings), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse), @(LWShelfPageSearch)]) {
        for (NSNumber *width in @[@1080, @1199, @1200, @1359, @1360, @1480, @2560]) {
            let layout = Layout(width.doubleValue, 680, (LWShelfPage)page.integerValue, LWShelfPlayerWidth, Books(20, 4));
            var x = 0.0;
            for (NSInteger p = LWShelfPageToday; p <= LWShelfPageSearch; p++) {
                let frame = [layout frameOfPage:p];
                XCTAssertEqual(frame.origin.x, x);
                x = CGRectGetMaxX(frame);
            }
            XCTAssertEqual(layout.leftRail.origin.x, x);
            x = CGRectGetMaxX(layout.leftRail);
            for (NSUInteger i = 0; i < 20; i++) {
                let frame = [layout frameOfBookAtIndex:i];
                XCTAssertEqual(frame.origin.x, x);
                XCTAssertGreaterThanOrEqual(frame.size.width, 2.5);
                XCTAssertEqual(frame.origin.x * 2, round(frame.origin.x * 2));
                x = CGRectGetMaxX(frame);
            }
            XCTAssertEqual(layout.rightRail.origin.x, x);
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
        let layout = Layout(1480, 900, (LWShelfPage)page.integerValue, LWShelfPlayerWidth, Books(16, 3));
        XCTAssertEqual([layout frameOfPage:(LWShelfPage)page.integerValue].size.width, width.doubleValue, @"page %@", page);
    }];
}

- (void)testClosedSpines {
    let layout = Layout(1480, 900, LWShelfPageNone, 0, Books(16, 0));

    XCTAssertEqual([layout frameOfPage:LWShelfPageToday].size.width, 58);
    XCTAssertEqual([layout frameOfPage:LWShelfPageSettings].size.width, 0);
    XCTAssertEqual([layout frameOfPage:LWShelfPageAllPodcasts].size.width, 58);
    XCTAssertEqual([layout frameOfPage:LWShelfPageBrowse].size.width, 58);
    XCTAssertEqual([layout frameOfPage:LWShelfPageSearch].size.width, 0);
}

- (void)testBrowsingNeedsLessRoomInASmallerWindow {
    XCTAssertEqual([Layout(1359, 900, LWShelfPageBrowse, 0, Books(3, 0)) frameOfPage:LWShelfPageBrowse].size.width, 1026);
}

- (void)testWithoutBooksThereAreNoRails {
    let layout = Layout(1480, 900, LWShelfPageNone, LWShelfPlayerWidth, @[]);

    XCTAssertTrue(CGRectIsEmpty(layout.leftRail));
    XCTAssertTrue(CGRectIsEmpty(layout.rightRail));
    XCTAssertEqual(layout.shelf.size.width, 1480 - 3 * 58 - 104);
}

- (void)testWithoutAPlayerTheRightRailIsMissing {
    let layout = Layout(1480, 900, LWShelfPageNone, 0, Books(4, 0));

    XCTAssertEqual(layout.leftRail.size.width, 20);
    XCTAssertTrue(CGRectIsEmpty(layout.rightRail));
    XCTAssertEqual(CGRectGetMaxX([layout frameOfBookAtIndex:3]), 1480);
}

- (void)testBooksStandOnTheFloorBelowTheOpenTop {
    let layout = Layout(1480, 900, LWShelfPageNone, 0, Books(4, 0));
    let book = [layout frameOfBookAtIndex:1];

    XCTAssertEqual(CGRectGetMinY(book), 6);
    XCTAssertEqual(CGRectGetMaxY(book), CGRectGetMinY(layout.floor));
    XCTAssertEqual(layout.floor.size.height, 7);
    XCTAssertEqual(CGRectGetMaxY(layout.floor), 900);
}

- (void)testAFrontStandsInTheMiddleOfItsGapButBetweenTheRails {
    let layout = Layout(1480, 900, LWShelfPageNone, LWShelfPlayerWidth, Books(16, 3));

    let middle = [layout frontOfBookAtIndex:8];
    XCTAssertEqual(middle.origin.y, 4);
    XCTAssertTrue(CGSizeEqualToSize(middle.size, CGSizeMake(580, 892)));
    XCTAssertEqualWithAccuracy(CGRectGetMidX(middle), CGRectGetMidX([layout frameOfBookAtIndex:8]), 0.5);
    XCTAssertEqual(CGRectGetMinX([layout frontOfBookAtIndex:0]), CGRectGetMaxX(layout.leftRail));
    XCTAssertEqual(CGRectGetMaxX([layout frontOfBookAtIndex:15]), CGRectGetMinX(layout.rightRail));
}

- (void)testWithoutPodcastsOfItsOwnTheShelfHasNoSpineForThem {
    LWShelfLayout *(^layout)(LWShelfPage) = ^(LWShelfPage page) {
        return [[LWShelfLayout alloc] initWithSize:CGSizeMake(1480, 900) page:page playerWidth:0 wide:Books(14, 0) scale:2 hidesAllPodcasts:YES];
    };
    XCTAssertEqual([layout(LWShelfPageToday) frameOfPage:LWShelfPageAllPodcasts].size.width, 0);
    XCTAssertEqual([layout(LWShelfPageToday) frameOfPage:LWShelfPageBrowse].origin.x, LWShelfSpineWidth + 482);
    XCTAssertGreaterThan([layout(LWShelfPageAllPodcasts) frameOfPage:LWShelfPageAllPodcasts].size.width, LWShelfSpineWidth);
}

// MARK: - The second sheet

- (LWShelfLayout *)layoutOfWidth:(CGFloat)width player:(CGFloat)player {
    let wide = [NSMutableArray<NSNumber *> new];
    for (NSUInteger i = 0; i < 12; i++) [wide addObject:@NO];
    return [[LWShelfLayout alloc] initWithSize:CGSizeMake(width, 900) page:LWShelfPageNone playerWidth:player wide:wide scale:2];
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
            for (NSUInteger i = 0; i < 12; i++) {
                let front = [layout frontOfBookAtIndex:i withEpisode:YES];
                let episode = CGRectOffset([layout frameOfEpisodeOnFront:front.size list:list], front.origin.x, front.origin.y);
                XCTAssertLessThanOrEqual(CGRectGetMaxX(episode), MAX(CGRectGetMaxX(layout.shelf), CGRectGetMaxX(front)) + 0.5);
                XCTAssertGreaterThanOrEqual(CGRectGetMinX(front), CGRectGetMinX(layout.shelf));
            }
        }
    }
}

@end
