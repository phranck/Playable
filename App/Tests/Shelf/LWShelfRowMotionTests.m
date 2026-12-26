//
//  LWShelfRowMotionTests.m
//  Where every book is at every moment, checked without a window.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfRowMotion.h"
#import "Macros.h"

@interface LWShelfRowMotionTests : XCTestCase
@property (nonatomic, strong) LWShelfRowMotion *motion;
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *sides;
@end

@implementation LWShelfRowMotionTests

static const CGFloat kHeight = 887;

static NSArray<NSString *> *Books(NSUInteger count) {
    let books = [NSMutableArray<NSString *> array];
    for (NSUInteger i = 0; i < count; i++) [books addObject:[NSString stringWithFormat:@"p%02lu", i]];
    return books;
}

- (void)setUp {
    self.motion = LWShelfRowMotion.new;
    self.sides = @{};
}

/// Moves to a new row at a moment and remembers its sides.
- (LWShelfRow *)move:(NSArray<NSString *> *)books upright:(NSArray<NSString *> *)upright room:(CGFloat)room at:(NSTimeInterval)time {
    let row = [[LWShelfRow alloc] initWithBooks:books bookIDs:books upright:[NSSet setWithArray:upright] sides:self.sides size:CGSizeMake(room, kHeight)];
    self.sides = row.sides;
    [self.motion moveToRow:row left:0 at:time animated:YES];
    return row;
}

/// The horizontal room a book covers, from its outermost corners.
static void Extent(LWShelfPose pose, CGFloat *left, CGFloat *right) {
    let reach = kHeight * sin(fabs(pose.angle)) + pose.width * cos(pose.angle);
    *left = pose.middle.x - reach / 2;
    *right = pose.middle.x + reach / 2;
}

- (void)assertNobodyMeets:(NSArray<NSString *> *)books at:(NSTimeInterval)time {
    for (NSUInteger i = 1; i < books.count; i++) {
        let one = [self.motion poseOfBook:books[i - 1] at:time], other = [self.motion poseOfBook:books[i] at:time];
        CGFloat a, b, c, d;
        Extent(one, &a, &b);
        Extent(other, &c, &d);
        // Whoever leans lies against the upper corner of its neighbor, so both share the room of the lean.
        let lean = MAX(one.angle < 0 ? 0 : kHeight * sin(one.angle), other.angle > 0 ? 0 : kHeight * sin(-other.angle));
        XCTAssertGreaterThan(c - b, -lean - 0.6, @"%@ at %.3f", books[i], time);
    }
}

- (void)testTheFirstRowStandsThereAtOnce {
    let row = [self move:Books(9) upright:@[] room:1162 at:10];
    XCTAssertEqual([self.motion timeLeftAt:10], 0);
    let pose = [self.motion poseOfBook:@"p02" at:10];
    XCTAssertEqualWithAccuracy(pose.middle.x, [row leftOfBookAtIndex:2] + pose.width / 2, 1e-9);
    XCTAssertEqual(pose.middle.y, kHeight / 2);
    XCTAssertEqual(pose.presence, 1);
}

- (void)testALeaningBookStandsOnItsFootAndTouchesItsNeighbor {
    let row = [self move:Books(9) upright:@[] room:1162 at:0];
    let pose = [self.motion poseOfBook:@"p05" at:0];
    CGFloat left, right;
    Extent(pose, &left, &right);
    XCTAssertEqualWithAccuracy(left, [row leftOfBookAtIndex:5], 1e-6, @"Its upper corner is at the neighbor");
    let lowest = pose.middle.y + (kHeight * cos(pose.angle) + pose.width * sin(fabs(pose.angle))) / 2;
    XCTAssertEqualWithAccuracy(lowest, kHeight, 1e-6, @"Its foot is on the floor");
}

- (void)testABookStraightensBeforeItIsUpright {
    [self move:Books(9) upright:@[] room:1162 at:0];
    let leaning = [self.motion poseOfBook:@"p05" at:0].angle;
    [self move:Books(9) upright:@[@"p05"] room:1162 at:1];
    XCTAssertEqualWithAccuracy([self.motion poseOfBook:@"p05" at:1].angle, leaning, 1e-9);
    XCTAssertEqualWithAccuracy([self.motion timeUntilUpright:@"p05" at:1], 0.28, 1e-6);
    XCTAssertEqual([self.motion timeUntilUpright:@"p02" at:1], 0);
    XCTAssertEqual([self.motion poseOfBook:@"p05" at:1.28].angle, 0);
    XCTAssertEqual([self.motion timeUntilUpright:@"p05" at:1.3], 0);
}

- (void)testNothingJumpsWheneverTheRowChanges {
    // Coming, going, broadcasts, sheets and windows, each in the middle of the motion before.
    NSMutableArray<NSString *> *more = [Books(9) mutableCopy];
    [more insertObject:@"p041" atIndex:5];
    [more insertObject:@"p001" atIndex:1];
    NSArray<NSArray *> *steps = @[@[Books(9), @[], @1162], @[Books(9), @[@"p05"], @1162], @[more, @[@"p05"], @1162], @[more, @[], @700],
        @[Books(5), @[], @700], @[Books(5), @[@"p03"], @1162], @[Books(12), @[], @1162], @[Books(2), @[], @1162], @[Books(9), @[], @82], @[Books(9), @[], @1162]];
    NSTimeInterval time = 0;
    for (NSArray *step in steps) {
        NSMutableDictionary<NSString *, NSValue *> *before = NSMutableDictionary.new;
        for (NSString *book in self.motion.books) {
            let pose = [self.motion poseOfBook:book at:time];
            before[book] = [NSValue valueWithBytes:&pose objCType:@encode(LWShelfPose)];
        }
        [self move:step[0] upright:step[1] room:[step[2] doubleValue] at:time];
        for (NSString *book in before) {
            LWShelfPose was;
            [before[book] getValue:&was size:sizeof was];
            let is = [self.motion poseOfBook:book at:time];
            XCTAssertEqualWithAccuracy(is.middle.x, was.middle.x, 0.01, @"%@", book);
            XCTAssertEqualWithAccuracy(is.angle, was.angle, 1e-4, @"%@", book);
            XCTAssertEqualWithAccuracy(is.presence, was.presence, 1e-6, @"%@", book);
        }
        time += 0.17;
    }
}

- (void)testFromOneFrameToTheNextNobodyJumps {
    [self move:Books(9) upright:@[] room:1162 at:0];
    NSMutableArray<NSString *> *more = [Books(9) mutableCopy];
    [more insertObject:@"p041" atIndex:5];
    [self move:more upright:@[@"p05"] room:900 at:1];
    var was = [NSMutableDictionary<NSString *, NSNumber *> new];
    for (NSTimeInterval time = 1; time < 2.2; time += 1 / 240.0) for (NSString *book in more) {
        let x = [self.motion poseOfBook:book at:time].middle.x;
        if (was[book]) XCTAssertLessThan(fabs(x - was[book].doubleValue), 9, @"%@ at %.3f", book, time);
        was[book] = @(x);
    }
}

- (void)testAGroupAtTheRightRestsWhilstASheetOpensAtTheLeft {
    [self move:Books(9) upright:@[] room:1162 at:0];
    let row = [[LWShelfRow alloc] initWithBooks:Books(9) bookIDs:Books(9) upright:NSSet.set sides:self.sides size:CGSizeMake(762, kHeight)];
    [self.motion moveToRow:row left:400 at:1 animated:YES];
    let right = [self.motion poseOfBook:@"p08" at:1].middle.x, left = [self.motion poseOfBook:@"p00" at:1].middle.x;
    for (NSTimeInterval time = 1; time < 2; time += 0.01) XCTAssertEqualWithAccuracy([self.motion poseOfBook:@"p08" at:time].middle.x, right, 1e-6);
    XCTAssertEqualWithAccuracy([self.motion poseOfBook:@"p00" at:2].middle.x, left + 400, 1e-6);
}

- (void)testTheSameRowDoesNotStartTheWayAnew {
    [self move:Books(9) upright:@[] room:1162 at:0];
    [self move:Books(9) upright:@[] room:900 at:1];
    let before = [self.motion poseOfBook:@"p08" at:1.3];
    [self move:Books(9) upright:@[] room:900 at:1.2];
    XCTAssertEqualWithAccuracy([self.motion poseOfBook:@"p08" at:1.3].middle.x, before.middle.x, 1e-6);
}

- (void)testANewBookNeverCoversItsNeighborsAndAppearsBetweenThem {
    [self move:Books(9) upright:@[] room:1162 at:0];
    NSMutableArray<NSString *> *more = [Books(9) mutableCopy];
    [more insertObject:@"p021" atIndex:3];
    [self move:more upright:@[] room:1162 at:1];
    XCTAssertEqual([self.motion poseOfBook:@"p021" at:1].presence, 0);
    for (NSTimeInterval time = 1; time < 2.2; time += 0.01) {
        let left = [self.motion poseOfBook:@"p02" at:time], new = [self.motion poseOfBook:@"p021" at:time];
        XCTAssertGreaterThanOrEqual(new.middle.x - new.width / 2, left.middle.x + left.width / 2 - 0.01);
    }
    XCTAssertEqual([self.motion poseOfBook:@"p021" at:2.2].presence, 1);
}

- (void)testALeavingBookFadesWhereItStoodAndIsForgotten {
    [self move:Books(9) upright:@[] room:1162 at:0];
    let place = [self.motion poseOfBook:@"p02" at:0].middle.x;
    NSMutableArray<NSString *> *fewer = [Books(9) mutableCopy];
    [fewer removeObject:@"p02"];
    [self move:fewer upright:@[] room:1162 at:1];
    XCTAssertEqualWithAccuracy([self.motion poseOfBook:@"p02" at:1.2].middle.x, place, 1e-6);
    XCTAssertLessThan([self.motion poseOfBook:@"p02" at:1.2].presence, 0.5);
    XCTAssertEqual([self.motion poseOfBook:@"p02" at:1.4].presence, 0);
    [self.motion forgetBook:@"p02"];
    XCTAssertFalse([self.motion.books containsObject:@"p02"]);
}

- (void)testLeaningBooksNeverMeetOnTheirWay {
    [self move:Books(14) upright:@[] room:1162 at:0];
    [self move:Books(14) upright:@[] room:800 at:1];
    for (NSTimeInterval time = 1; time < 2.3; time += 0.01) [self assertNobodyMeets:Books(14) at:time];
    [self move:Books(14) upright:@[] room:1162 at:3];
    for (NSTimeInterval time = 3; time < 4.3; time += 0.01) [self assertNobodyMeets:Books(14) at:time];
}

- (void)testWithoutMotionEverythingIsThereAtOnce {
    [self move:Books(9) upright:@[] room:1162 at:0];
    let row = [[LWShelfRow alloc] initWithBooks:Books(5) bookIDs:Books(5) upright:NSSet.set sides:self.sides size:CGSizeMake(700, kHeight)];
    [self.motion moveToRow:row left:0 at:1 animated:NO];
    XCTAssertEqual([self.motion timeLeftAt:1], 0);
    XCTAssertEqual([self.motion poseOfBook:@"p03" at:1].angle, [row angleOfBookAtIndex:3]);
    XCTAssertEqual(self.motion.books.count, 5U);
}

@end
