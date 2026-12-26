//
//  LWShelfPlacesTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfPlaces.h"
#import "Macros.h"

@interface LWShelfPlacesTests : XCTestCase
@end

@implementation LWShelfPlacesTests

- (LWShelfRow *)rowOf:(NSArray<NSArray<NSString *> *> *)groups width:(CGFloat)width {
    let sides = [NSMutableDictionary<NSString *, NSNumber *> new];
    for (NSString *book in groups[0]) sides[book] = @(LWShelfSideLeft);
    for (NSString *book in groups[1]) sides[book] = @(LWShelfSideRight);
    let books = [groups[0] arrayByAddingObjectsFromArray:groups[1]];
    return [[LWShelfRow alloc] initWithBooks:books bookIDs:books upright:NSSet.set sides:sides exactly:YES size:CGSizeMake(width, 800)];
}

- (CGFloat)middleOf:(NSString *)book in:(LWShelfRow *)row {
    let index = [row.books indexOfObject:book];
    return [row leftOfBookAtIndex:index] + [row widthOfBookAtIndex:index] / 2;
}

- (void)testEveryPlaceIsWhereTheRowPutsTheBook {
    let groups = @[@[@"a", @"b", @"c"], @[@"d", @"e"]];
    for (NSNumber *width in @[@1200, @200]) for (NSString *book in @[@"a", @"c", @"d", @"e"]) {
        let row = [self rowOf:groups width:width.doubleValue];
        let places = [[LWShelfPlaces alloc] initWithRow:row book:book];
        XCTAssertEqualObjects([places groupsAtPlace:places.present], groups);
        for (NSUInteger place = 0; place < 6; place++) {
            let next = [self rowOf:[places groupsAtPlace:place] width:width.doubleValue];
            XCTAssertEqual([places placeNearestTo:[self middleOf:book in:next] after:place], place);
            XCTAssertEqual([[LWShelfPlaces alloc] initWithRow:next book:book].present, place);
        }
    }
}

- (void)testAStepCrossesTheGapAndEndsAtTheRails {
    let places = [[LWShelfPlaces alloc] initWithRow:[self rowOf:@[@[@"a", @"b"], @[@"c"]] width:1200] book:@"b"];
    XCTAssertEqualObjects([places groupsAtPlace:[places placeBeside:1]], (@[@[@"a"], @[@"b", @"c"]]));
    XCTAssertEqualObjects([places groupsAtPlace:[places placeBeside:-1]], (@[@[@"b", @"a"], @[@"c"]]));
    let row = [self rowOf:@[@[@"a", @"b"], @[@"c"]] width:1200];
    XCTAssertEqual([[[LWShelfPlaces alloc] initWithRow:row book:@"c"] placeBeside:1], NSNotFound);
    XCTAssertEqual([[[LWShelfPlaces alloc] initWithRow:row book:@"a"] placeBeside:-1], NSNotFound);
}

/// Without a gap the two groups cannot be told apart, so every step has to be seen.
- (void)testInAFullRowEveryStepMovesTheBook {
    let places = [[LWShelfPlaces alloc] initWithRow:[self rowOf:@[@[@"a", @"b"], @[@"c"]] width:50] book:@"b"];
    XCTAssertEqualObjects([places groupsAtPlace:[places placeBeside:1]], (@[@[@"a"], @[@"c", @"b"]]));
}

- (void)testABookCanBeTheFirstOfAnEmptyGroup {
    let places = [[LWShelfPlaces alloc] initWithRow:[self rowOf:@[@[@"a", @"b"], @[]] width:1200] book:@"a"];
    XCTAssertEqualObjects([places groupsAtPlace:[places placeNearestTo:1190 after:0]], (@[@[@"b"], @[@"a"]]));
}

@end
