//
//  LWShelfDigitsTests.m
//  Which podcast each digit opens, and that it never changes by itself.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfDigits.h"
#import "Macros.h"

static NSString *const kSuite = @"LWShelfDigitsTests";

@interface LWShelfDigitsTests : XCTestCase
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWShelfDigits *digits;
@end

@implementation LWShelfDigitsTests

- (void)setUp {
    self.defaults = [[NSUserDefaults alloc] initWithSuiteName:kSuite];
    [self.defaults removePersistentDomainForName:kSuite];
    self.digits = [[LWShelfDigits alloc] initWithDefaults:self.defaults];
}

- (void)tearDown { [self.defaults removePersistentDomainForName:kSuite]; }

/// The podcasts at 4 to 9 in one word, with a dash for a free digit.
- (NSString *)row {
    let row = NSMutableString.new;
    for (NSUInteger digit = LWShelfFirstDigit; digit <= LWShelfLastDigit; digit++) [row appendString:[self.digits podcastAtDigit:digit] ?: @"-"];
    return row;
}

- (void)testAPinnedPodcastGetsTheLowestFreeDigit {
    [self.digits keepPodcasts:@[@"a"]];
    [self.digits keepPodcasts:@[@"a", @"b"]];
    XCTAssertEqualObjects(self.row, @"ab----");
    XCTAssertEqual([self.digits digitOfPodcast:@"b"], 5);
    XCTAssertEqual([self.digits digitOfPodcast:@"x"], 0);
}

- (void)testNothingMovesWhenAPodcastLeaves {
    [self.digits keepPodcasts:@[@"a", @"b", @"c"]];
    [self.digits keepPodcasts:@[@"a", @"c"]];
    XCTAssertEqualObjects(self.row, @"a-c---");
    [self.digits keepPodcasts:@[@"a", @"c", @"d"]];
    XCTAssertEqualObjects(self.row, @"adc---");
}

- (void)testTheFirstPodcastWithoutADigitTakesAFreedOne {
    [self.digits keepPodcasts:@[@"a", @"b", @"c", @"d", @"e", @"f", @"g", @"h"]];
    XCTAssertEqualObjects(self.row, @"abcdef");
    [self.digits keepPodcasts:@[@"a", @"b", @"d", @"e", @"f", @"g", @"h"]];
    XCTAssertEqualObjects(self.row, @"abgdef");
}

- (void)testATakenDigitIsExchanged {
    [self.digits keepPodcasts:@[@"a", @"b", @"c"]];
    [self.digits giveDigit:6 toPodcast:@"a"];
    XCTAssertEqualObjects(self.row, @"cba---");
    [self.digits giveDigit:9 toPodcast:@"a"];
    XCTAssertEqualObjects(self.row, @"cb---a");
}

- (void)testAPodcastWithoutADigitTakesOneAway {
    [self.digits keepPodcasts:@[@"a", @"b", @"c", @"d", @"e", @"f", @"g"]];
    [self.digits giveDigit:4 toPodcast:@"g"];
    XCTAssertEqualObjects(self.row, @"gbcdef");
    XCTAssertEqual([self.digits digitOfPodcast:@"a"], 0);
}

- (void)testOnlySixDigitsExist {
    [self.digits keepPodcasts:@[@"a"]];
    [self.digits giveDigit:3 toPodcast:@"a"];
    [self.digits giveDigit:10 toPodcast:@"a"];
    [self.digits giveDigit:5 toPodcast:@"x"];
    XCTAssertEqualObjects(self.row, @"a-----", @"Nobody gets a digit without being in the shelf");
}

- (void)testDigitsOutliveTheApp {
    [self.digits keepPodcasts:@[@"a", @"b"]];
    [self.digits giveDigit:8 toPodcast:@"a"];
    self.digits = [[LWShelfDigits alloc] initWithDefaults:self.defaults];
    XCTAssertEqualObjects(self.row, @"-b--a-");
}

- (void)testBrokenValuesAreIgnored {
    [self.defaults setObject:@{@"a": @"4", @"b": @77, @"c": @5, @"d": @5} forKey:@"LWShelfDigits"];
    self.digits = [[LWShelfDigits alloc] initWithDefaults:self.defaults];
    [self.digits keepPodcasts:@[@"a", @"b", @"c", @"d"]];
    let seen = [NSCountedSet new];
    for (NSString *podcast in @[@"a", @"b", @"c", @"d"]) [seen addObject:@([self.digits digitOfPodcast:podcast])];
    XCTAssertEqual(seen.count, 4);
    XCTAssertFalse([seen containsObject:@0]);
}

@end
