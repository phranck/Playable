//
//  LWShelfSortingTests.m
//  Alphabet, color and the own order.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWCoverColors.h"
#import "LWShelfSorting.h"
#import "LWShelfState.h"
#import "Macros.h"

static NSString *const kSuite = @"LWShelfSortingTests";

@interface LWShelfSortingTests : XCTestCase
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWShelfSorting *sorting;
@end

@implementation LWShelfSortingTests

- (void)setUp {
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    [self.defaults removePersistentDomainForName:kSuite];
    self.sorting = [[LWShelfSorting alloc] initWithDefaults:self.defaults];
}

- (void)tearDown { [self.defaults removePersistentDomainForName:kSuite]; }

/// One podcast for each letter, with the letter as ID and name.
static NSArray<LWShelfPodcast *> *Podcasts(NSString *letters) {
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];
    for (NSString *letter in Letters(letters)) [podcasts addObject:[[LWShelfPodcast alloc] initWithIdentifier:letter name:letter]];
    return podcasts;
}

static NSArray<NSString *> *Letters(NSString *letters) {
    let all = [NSMutableArray<NSString *> new];
    for (NSUInteger i = 0; i < letters.length; i++) [all addObject:[letters substringWithRange:NSMakeRange(i, 1)]];
    return all;
}

/// The letters from left to right, with a bar between the groups of the own order.
static NSString *Shown(LWShelfSorting *sorting, NSString *letters) {
    let books = (NSArray<NSString *> *)[[sorting sort:Podcasts(letters)] valueForKey:@"identifier"];
    let sides = [sorting sidesOfBooks:Podcasts(letters)];
    let shown = NSMutableString.new;
    var last = LWShelfSideLeft;
    for (NSString *book in books) {
        let side = (LWShelfSide)sides[book].integerValue;
        if (side != last) [shown appendString:@"|"];
        last = side;
        [shown appendString:book];
    }
    return shown;
}

- (void)arrange:(NSString *)left right:(NSString *)right moved:(NSString *)moved {
    [self.sorting arrangeLeft:Letters(left) right:Letters(right) moved:moved];
}

- (void)testTheAlphabetIsTheFirstOrder {
    XCTAssertEqual(self.sorting.kind, LWShelfOrderKindAlphabet);
    XCTAssertEqualObjects(Shown(self.sorting, @"cab"), @"abc");
    XCTAssertNil([self.sorting sidesOfBooks:Podcasts(@"a")], @"The row divides the books");
}

- (void)testColorsStandLikeARainbowWithTheGraysBehind {
    NSDictionary<NSString *, NSNumber *> *colors = @{@"a": @0x202020, @"b": @0x2040c0, @"c": @0xf4f4f4, @"d": @0x30a040, @"e": @0xc02020, @"f": @0xe0c020};
    self.sorting.colorOfBook = ^(LWShelfPodcast *podcast) { return colors[podcast.identifier].unsignedIntValue; };
    self.sorting.kind = LWShelfOrderKindColor;
    XCTAssertEqualObjects(Shown(self.sorting, @"abcdef"), @"efdbca");
}

- (void)testBooksOfOneColorStandInAlphabeticalOrder {
    self.sorting.colorOfBook = ^(LWShelfPodcast *podcast) { return 0xc02020U; };
    self.sorting.kind = LWShelfOrderKindColor;
    XCTAssertEqualObjects(Shown(self.sorting, @"bca"), @"abc");
}

- (void)testAMovedBookMakesTheOrderTheOwnOne {
    [self arrange:@"bca" right:@"de" moved:@"a"];
    XCTAssertEqual(self.sorting.kind, LWShelfOrderKindOwn);
    XCTAssertEqualObjects(Shown(self.sorting, @"abcde"), @"bca|de");
}

- (void)testTheOwnOrderSurvivesARestartOnceItIsCommitted {
    [self arrange:@"bca" right:@"de" moved:@"a"];
    XCTAssertEqual([[LWShelfSorting alloc] initWithDefaults:self.defaults].kind, LWShelfOrderKindAlphabet);
    [self.sorting commit];
    let next = [[LWShelfSorting alloc] initWithDefaults:self.defaults];
    XCTAssertEqual(next.kind, LWShelfOrderKindOwn);
    XCTAssertEqualObjects(Shown(next, @"abcde"), @"bca|de");
    XCTAssertEqualObjects(next.ownOrder, (@{@"left": @[@"b", @"c", @"a"], @"right": @[@"d", @"e"]}));
}

- (void)testRevertingReturnsToWhatWasKept {
    [self arrange:@"bca" right:@"de" moved:@"a"];
    [self.sorting revert];
    XCTAssertEqual(self.sorting.kind, LWShelfOrderKindAlphabet);
    XCTAssertEqualObjects(self.sorting.ownOrder, (@{@"left": @[], @"right": @[]}));

    [self arrange:@"bca" right:@"de" moved:@"a"];
    [self.sorting commit];
    [self arrange:@"bc" right:@"dea" moved:@"a"];
    [self.sorting revert];
    XCTAssertEqualObjects(Shown(self.sorting, @"abcde"), @"bca|de");
}

- (void)testAPodcastThatReturnsStandsWhereItStood {
    [self arrange:@"dxc" right:@"yb" moved:@"x"];
    [self.sorting commit];
    XCTAssertEqualObjects(Shown(self.sorting, @"bcd"), @"dc|b");
    XCTAssertEqualObjects(Shown(self.sorting, @"bcdxy"), @"dxc|yb");
}

/// The server gives a podcast another ID than its feed does, and is not there at every start.
- (void)testAPodcastKeepsItsPlaceOnceTheServerKnowsIt {
    [self arrange:@"cb" right:@"a" moved:@"c"];
    let live = [[LWShelfPodcast alloc] initWithIdentifier:@"channel" name:@"Z"];
    live.bookID = @"c";
    let podcasts = [Podcasts(@"ab") arrayByAddingObject:live];
    XCTAssertEqualObjects([[self.sorting sort:podcasts] valueForKey:@"identifier"], (@[@"channel", @"b", @"a"]));
    XCTAssertEqualObjects([self.sorting sidesOfBooks:podcasts], (@{@"channel": @(LWShelfSideLeft), @"b": @(LWShelfSideLeft), @"a": @(LWShelfSideRight)}));
}

- (void)testAPodcastOutsideTheShelfKeepsItsPlaceWhilstOthersMove {
    [self arrange:@"dxc" right:@"yb" moved:@"x"];
    [self.sorting commit];
    // Without x and y, d goes to the right group. x followed d, but it stays.
    [self arrange:@"c" right:@"bd" moved:@"d"];
    [self.sorting commit];
    XCTAssertEqualObjects(Shown(self.sorting, @"bcdxy"), @"xc|ybd");
}

- (void)testAPodcastWithoutAPlaceStandsAtTheEnd {
    [self arrange:@"cb" right:@"e" moved:@"b"];
    XCTAssertEqualObjects(Shown(self.sorting, @"edcba"), @"cb|ead");
    [self arrange:@"cbe" right:@"" moved:@"e"];
    XCTAssertEqualObjects(Shown(self.sorting, @"edcba"), @"cbead", @"Without a right group there is one group");
}

- (void)testAnotherOrderLeavesTheOwnOneKnown {
    [self arrange:@"cb" right:@"a" moved:@"c"];
    [self.sorting commit];
    self.sorting.kind = LWShelfOrderKindAlphabet;
    XCTAssertEqualObjects(Shown(self.sorting, @"cba"), @"abc");
    let next = [[LWShelfSorting alloc] initWithDefaults:self.defaults];
    XCTAssertEqual(next.kind, LWShelfOrderKindAlphabet);
    next.kind = LWShelfOrderKindOwn;
    XCTAssertEqualObjects(Shown(next, @"cba"), @"cb|a");
}

- (void)testDamagedValuesCountAsNothing {
    [self.defaults setObject:@{@"left": @[@"a", @3, @"b", @"a"], @"right": @"b"} forKey:@"LWShelfOwnOrder"];
    [self.defaults setObject:@"far" forKey:@"LWShelfOrderKind"];
    let next = [[LWShelfSorting alloc] initWithDefaults:self.defaults];
    XCTAssertEqual(next.kind, LWShelfOrderKindAlphabet);
    XCTAssertEqualObjects(next.ownOrder, (@{@"left": @[@"a", @"b"], @"right": @[]}));
}

- (void)testTheShelfFollowsItsSorting {
    let state = LWShelfState.new;
    let podcasts = Podcasts(@"abcd");
    for (LWShelfPodcast *podcast in podcasts) podcast.subscribed = YES;
    [state updatePodcasts:podcasts];
    state.sorting = self.sorting;
    [self arrange:@"dba" right:@"c" moved:@"d"];
    [state sortBooks];
    XCTAssertEqualObjects([state.books valueForKey:@"identifier"], Letters(@"dbac"));
    [state updatePodcasts:podcasts];
    XCTAssertEqualObjects([state.books valueForKey:@"identifier"], Letters(@"dbac"));
}

@end
