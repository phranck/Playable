//
//  LWShelfListsTests.m
//  Which podcasts the pages of the shelf show, and in which order.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfLists.h"
#import "Macros.h"

@interface LWShelfListsTests : XCTestCase
@end

@implementation LWShelfListsTests

/// A podcast with its name as ID.
static LWShelfPodcast *Podcast(NSString *name, BOOL isSubscribed, LWShelfBroadcast broadcast) {
    let podcast = [[LWShelfPodcast alloc] initWithIdentifier:name name:name];
    podcast.subscribed = isSubscribed;
    podcast.broadcast = broadcast;
    return podcast;
}

/// A quiet podcast nobody follows, last active a number of days ago.
static LWShelfPodcast *Quiet(NSString *name, NSInteger days, NSInteger followers) {
    let podcast = Podcast(name, NO, LWShelfBroadcastNone);
    podcast.lastActivity = [NSDate dateWithTimeIntervalSinceReferenceDate:-86400.0 * days];
    podcast.followers = followers;
    return podcast;
}

static NSArray<NSString *> *Names(NSArray<LWShelfPodcast *> *podcasts) { return [podcasts valueForKey:@"name"]; }

// MARK: - Today

- (void)testEverythingOnAirStartsWithTheSubscriptions {
    let podcasts = @[Podcast(@"Zebra", NO, LWShelfBroadcastLive), Podcast(@"Quiet", YES, LWShelfBroadcastNone), Podcast(@"wrint", YES, LWShelfBroadcastLive),
                     Podcast(@"Anton", NO, LWShelfBroadcastEnding), Podcast(@"Bahn", YES, LWShelfBroadcastBreak)];

    XCTAssertEqualObjects(Names([LWShelfLists podcastsOnAirAmong:podcasts]), (@[@"wrint", @"Bahn", @"Anton", @"Zebra"]));
}

- (void)testWhatCanBeHeardStandsBeforeWhatIsAboutToStart {
    let podcasts = @[Podcast(@"A", YES, LWShelfBroadcastSoon), Podcast(@"B", YES, LWShelfBroadcastBreak), Podcast(@"C", YES, LWShelfBroadcastLive)];

    XCTAssertEqualObjects(Names([LWShelfLists podcastsOnAirAmong:podcasts]), (@[@"C", @"B", @"A"]));
}

// MARK: - All Podcasts

- (void)testTheWallHoldsEverySubscriptionByName {
    let podcasts = @[Podcast(@"wrint", YES, LWShelfBroadcastNone), Podcast(@"Other", NO, LWShelfBroadcastLive), Podcast(@"Ägypten", YES, LWShelfBroadcastNone),
                     Podcast(@"Bahn", YES, LWShelfBroadcastLive)];

    XCTAssertEqualObjects(Names([LWShelfLists subscriptionsAmong:podcasts]), (@[@"Ägypten", @"Bahn", @"wrint"]));
}

- (void)testEveryFilterKnowsWhatItKeeps {
    let live = Podcast(@"Live", YES, LWShelfBroadcastLive), pinned = Podcast(@"Pinned", YES, LWShelfBroadcastNone);
    pinned.pinned = YES;

    XCTAssertTrue([LWShelfLists filter:LWShelfFilterAll keeps:live]);
    XCTAssertTrue([LWShelfLists filter:LWShelfFilterAll keeps:pinned]);
    XCTAssertTrue([LWShelfLists filter:LWShelfFilterLive keeps:live]);
    XCTAssertFalse([LWShelfLists filter:LWShelfFilterLive keeps:pinned]);
    XCTAssertFalse([LWShelfLists filter:LWShelfFilterInShelf keeps:live]);
    XCTAssertTrue([LWShelfLists filter:LWShelfFilterInShelf keeps:pinned]);
}

// MARK: - Browse

- (void)testActivityPutsBroadcastsFirstAndTheUnknownLast {
    let unknown = Podcast(@"Unknown", NO, LWShelfBroadcastNone);
    let podcasts = @[unknown, Quiet(@"Old", 9, 0), Quiet(@"New", 1, 0), Podcast(@"Live", NO, LWShelfBroadcastLive)];

    XCTAssertEqualObjects(Names([LWShelfLists podcasts:podcasts orderedBy:LWShelfOrderActivity]), (@[@"Live", @"New", @"Old", @"Unknown"]));
}

- (void)testNamesAndFollowersDecideWhenAsked {
    let podcasts = @[Quiet(@"b", 1, 5), Quiet(@"C", 2, 90), Quiet(@"A", 3, 5)];

    XCTAssertEqualObjects(Names([LWShelfLists podcasts:podcasts orderedBy:LWShelfOrderName]), (@[@"A", @"b", @"C"]));
    XCTAssertEqualObjects(Names([LWShelfLists podcasts:podcasts orderedBy:LWShelfOrderFollowers]), (@[@"C", @"A", @"b"]));
}

// MARK: - First start

- (void)testSuggestionsAreLiveFirstAndThenPopular {
    let podcasts = @[Quiet(@"Small", 1, 2), Quiet(@"Big", 400, 900), Quiet(@"Middle", 3, 50), Podcast(@"Live", NO, LWShelfBroadcastLive)];

    XCTAssertEqualObjects(Names([LWShelfLists suggestionsAmong:podcasts limit:3]), (@[@"Live", @"Big", @"Middle"]));
    XCTAssertEqual([LWShelfLists suggestionsAmong:podcasts limit:14].count, 4);
}

@end
