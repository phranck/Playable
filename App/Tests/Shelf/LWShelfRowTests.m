//
//  LWShelfRowTests.m
//  How the books stand and lean, checked without a window.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfRow.h"
#import "Macros.h"

@interface LWShelfRowTests : XCTestCase
@end

@implementation LWShelfRowTests

static const CGFloat kHeight = 887;

static NSArray<NSString *> *Books(NSUInteger count) {
    let books = [NSMutableArray<NSString *> array];
    for (NSUInteger i = 0; i < count; i++) [books addObject:[NSString stringWithFormat:@"p%02lu", i]];
    return books;
}

static LWShelfRow *Row(NSArray<NSString *> *books, CGFloat room, NSSet<NSString *> *upright, NSDictionary<NSString *, NSNumber *> *sides) {
    return [[LWShelfRow alloc] initWithBooks:books bookIDs:books upright:upright ?: NSSet.set sides:sides ?: @{} size:CGSizeMake(room, kHeight)];
}

static NSUInteger RightCount(LWShelfRow *row) {
    return [row.sides.allValues filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"self == %@", @(LWShelfSideRight)]].count;
}

/// How far a leaning book reaches beyond its own width.
static CGFloat Reach(LWShelfRow *row, NSUInteger index) { return kHeight * sin(fabs([row angleOfBookAtIndex:index])); }

- (void)testAWidthBelongsToThePodcastAlone {
    for (NSNumber *count in @[@2, @20, @40]) for (NSNumber *room in @[@82, @762, @1162, @2242]) {
        let row = Row(Books(count.unsignedIntegerValue), room.doubleValue, [NSSet setWithObject:@"p01"], nil);
        XCTAssertEqual([row widthOfBookAtIndex:0], [LWShelfRow widthOfBook:@"p00"]);
        XCTAssertEqual([row widthOfBookAtIndex:1], [LWShelfRow widthOfBook:@"p01"]);
    }
}

- (void)testUpToThreeBooksStandAtTheLeftAndMoreInTwoGroups {
    NSDictionary<NSNumber *, NSNumber *> *right = @{@1: @0, @2: @0, @3: @0, @4: @2, @5: @2, @9: @3, @14: @5, @20: @7};
    [right enumerateKeysAndObjectsUsingBlock:^(NSNumber *count, NSNumber *expected, BOOL *stop) {
        XCTAssertEqual(RightCount(Row(Books(count.unsignedIntegerValue), 1162, nil, nil)), expected.unsignedIntegerValue, @"%@", count);
    }];
}

- (void)testBothGroupsTouchTheirRailsAndTheRestStaysFree {
    let row = Row(Books(9), 1162, nil, nil);
    XCTAssertEqual([row leftOfBookAtIndex:0], 0);
    XCTAssertEqual([row leftOfBookAtIndex:8] + [row widthOfBookAtIndex:8], 1162);
    for (NSUInteger i = 1; i < 9; i++) {
        let gap = [row leftOfBookAtIndex:i] - [row leftOfBookAtIndex:i - 1] - [row widthOfBookAtIndex:i - 1];
        if (i == 6) XCTAssertGreaterThan(gap, 500);
        else XCTAssertEqual(gap, 0);
    }
    XCTAssertEqual(row.overflow, 0);
}

- (void)testOnlyTheInnermostBookOfEachGroupLeansOutward {
    let row = Row(Books(9), 1162, nil, nil);
    for (NSUInteger i = 0; i < 9; i++) {
        let angle = [row angleOfBookAtIndex:i];
        if (i == 5) XCTAssertLessThan(angle, 0);
        else if (i == 6) XCTAssertGreaterThan(angle, 0);
        else XCTAssertEqual(angle, 0);
    }
    // Less would let it fall back upright, more would look as if it slipped.
    for (NSNumber *index in @[@5, @6]) {
        let extra = fabs([row angleOfBookAtIndex:index.unsignedIntegerValue]) - atan([row widthOfBookAtIndex:index.unsignedIntegerValue] / kHeight);
        XCTAssertGreaterThanOrEqual(extra * 180 / M_PI, 0.9 - 1e-9);
        XCTAssertLessThan(extra * 180 / M_PI, 1.7);
    }
}

- (void)testABookAloneHasNothingToLeanAgainst {
    XCTAssertEqual([Row(Books(1), 1162, nil, nil) angleOfBookAtIndex:0], 0);
    XCTAssertLessThan([Row(Books(2), 1162, nil, nil) angleOfBookAtIndex:1], 0);
}

- (void)testAnUprightBookLeavesEveryPlaceAsItIs {
    let leaning = Row(Books(9), 1162, nil, nil), upright = Row(Books(9), 1162, [NSSet setWithObject:@"p05"], nil);
    XCTAssertEqual([upright angleOfBookAtIndex:5], 0);
    XCTAssertEqual([upright angleOfBookAtIndex:6], [leaning angleOfBookAtIndex:6]);
    for (NSUInteger i = 0; i < 9; i++) XCTAssertEqual([upright leftOfBookAtIndex:i], [leaning leftOfBookAtIndex:i]);
}

- (void)testLeaningBooksNeverMeet {
    for (NSUInteger count = 2; count <= 20; count++) for (CGFloat room = 60; room < 1400; room += 13) {
        let row = Row(Books(count), room, nil, nil);
        var used = 0.0;
        for (NSUInteger i = 0; i < count; i++) used += [row widthOfBookAtIndex:i] + Reach(row, i);
        BOOL leans = NO;
        for (NSUInteger i = 0; i < count; i++) leans |= [row angleOfBookAtIndex:i] != 0;
        if (leans) XCTAssertLessThanOrEqual(used, room - 36 + 1e-6, @"%lu in %.0f", count, room);
    }
}

- (void)testARowThatDoesNotFitStandsCloseAndOverflows {
    let row = Row(Books(20), 762, nil, nil);
    var x = 0.0;
    for (NSUInteger i = 0; i < 20; i++) {
        XCTAssertEqual([row leftOfBookAtIndex:i], x);
        XCTAssertEqual([row angleOfBookAtIndex:i], 0);
        x += [row widthOfBookAtIndex:i];
    }
    XCTAssertEqual(row.overflow, x - 762);
}

- (void)testScrollingBringsABookIntoViewWithAPartOfItsNeighbor {
    let row = Row(Books(20), 762, nil, nil);
    XCTAssertEqual([row scrollShowingBookAtIndex:0 from:row.overflow], 0);
    XCTAssertEqual([row scrollShowingBookAtIndex:19 from:0], row.overflow);
    XCTAssertEqual([row scrollShowingBookAtIndex:4 from:0], 0, @"It is seen already");
    let scroll = [row scrollShowingBookAtIndex:16 from:0];
    XCTAssertEqual([row leftOfBookAtIndex:16] + [row widthOfBookAtIndex:16] + 34, scroll + 762);
    XCTAssertEqual([Row(Books(5), 762, nil, nil) scrollShowingBookAtIndex:4 from:0], 0);
}

- (void)testBooksKeepTheirSideWhenOthersComeAndGo {
    let before = Row(Books(9), 1162, nil, nil);
    NSMutableArray<NSString *> *books = [Books(9) mutableCopy];
    [books insertObject:@"p001" atIndex:1];
    [books insertObject:@"p021" atIndex:4];
    let more = Row(books, 1162, nil, before.sides);
    for (NSString *book in before.sides) XCTAssertEqualObjects(more.sides[book], before.sides[book], @"%@", book);
    XCTAssertEqualObjects(more.sides[@"p021"], @(LWShelfSideLeft));

    [books removeObject:@"p07"];
    let fewer = Row(books, 1162, nil, more.sides);
    for (NSString *book in fewer.sides) XCTAssertEqualObjects(fewer.sides[book], more.sides[book], @"%@", book);
}

- (void)testAGroupThatBecameTooSmallOrTooLargeIsFilledUp {
    let before = Row(Books(10), 1162, nil, nil);
    let left = [Books(10) subarrayWithRange:NSMakeRange(0, 6)];
    XCTAssertEqual(RightCount(Row(left, 1162, nil, before.sides)), 2U, @"Nobody is left at the right");
    let right = [Books(10) subarrayWithRange:NSMakeRange(4, 6)];
    XCTAssertEqual(RightCount(Row(right, 1162, nil, before.sides)), 3U, @"At most a half");
}

/// Two rows of the same podcasts differ where their books do, and the same books stand alike whatever they are found by.
- (void)testWidthAndLeanFollowTheBookAndNotThePodcast {
    let podcasts = @[@"a", @"b", @"c", @"d", @"e", @"f"], books = @[@"1", @"2", @"917393e3-1b1e-5cef-ace4-edaa54e1f810", @"p03", @"p04", @"p05"];
    let size = CGSizeMake(1162, kHeight);
    let row = [[LWShelfRow alloc] initWithBooks:podcasts bookIDs:books upright:NSSet.set sides:@{} size:size];
    let same = [[LWShelfRow alloc] initWithBooks:books bookIDs:books upright:NSSet.set sides:@{} size:size];
    XCTAssertEqualObjects(row.books, podcasts);
    XCTAssertEqualObjects([NSSet setWithArray:row.sides.allKeys], [NSSet setWithArray:podcasts]);
    for (NSUInteger i = 0; i < books.count; i++) {
        XCTAssertEqual([row widthOfBookAtIndex:i], [LWShelfRow widthOfBook:books[i]]);
        XCTAssertEqual([row leftOfBookAtIndex:i], [same leftOfBookAtIndex:i]);
        XCTAssertEqual([row angleOfBookAtIndex:i], [same angleOfBookAtIndex:i]);
    }
}

/// The row of a listener's own order, with as many books at the left as said.
static LWShelfRow *OwnRow(NSUInteger count, NSUInteger left) {
    let books = Books(count);
    let sides = [NSMutableDictionary<NSString *, NSNumber *> dictionary];
    for (NSUInteger i = 0; i < count; i++) sides[books[i]] = @(i < left ? LWShelfSideLeft : LWShelfSideRight);
    return [[LWShelfRow alloc] initWithBooks:books bookIDs:books upright:NSSet.set sides:sides exactly:YES size:CGSizeMake(1162, kHeight)];
}

- (void)testAnOwnOrderDividesTheRowExactly {
    for (NSUInteger count = 1; count <= 12; count++) for (NSUInteger left = 0; left <= count; left++) {
        let row = OwnRow(count, left);
        XCTAssertEqual(RightCount(row), count - left);
        for (NSUInteger i = 0; i < count; i++) {
            let angle = [row angleOfBookAtIndex:i];
            if (i + 1 == left && left > 1) XCTAssertLessThan(angle, 0, @"%lu of %lu", left, count);
            else if (i == left && count - left > 1) XCTAssertGreaterThan(angle, 0, @"%lu of %lu", left, count);
            else XCTAssertEqual(angle, 0, @"%lu of %lu", left, count);
        }
        if (left) XCTAssertEqual([row leftOfBookAtIndex:0], 0);
        if (left < count) XCTAssertEqual([row leftOfBookAtIndex:count - 1] + [row widthOfBookAtIndex:count - 1], 1162);
    }
}

/// Another order mixes the groups. Then they say nothing, and the row divides the books as if it saw them for the first time.
- (void)testGroupsThatAnotherOrderMixedAreForgotten {
    let books = [NSMutableArray<NSString *> new];
    let sides = [NSMutableDictionary<NSString *, NSNumber *> new];
    for (NSUInteger i = 0; i < 12; i++) {
        [books addObject:[NSString stringWithFormat:@"p%lu", i]];
        sides[books[i]] = @(i % 3 == 2 ? LWShelfSideLeft : LWShelfSideRight);
    }
    let size = CGSizeMake(1200, 500);
    let fresh = [[LWShelfRow alloc] initWithBooks:books bookIDs:books upright:NSSet.set sides:@{} size:size];
    let mixed = [[LWShelfRow alloc] initWithBooks:books bookIDs:books upright:NSSet.set sides:sides size:size];
    XCTAssertEqualObjects(mixed.sides, fresh.sides);
}

@end
