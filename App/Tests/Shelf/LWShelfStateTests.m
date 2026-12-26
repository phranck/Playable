//
//  LWShelfStateTests.m
//  Who stands in the shelf, in which order, and what is open.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfState.h"
#import "Macros.h"

@interface LWShelfStateTests : XCTestCase
@property (nonatomic, strong) LWShelfState *state;
@end

@implementation LWShelfStateTests

- (void)setUp {
    self.state = LWShelfState.new;
}

/// A podcast with its name as ID, followed and last active a number of days ago.
static LWShelfPodcast *Followed(NSString *name, NSInteger days) {
    let podcast = [[LWShelfPodcast alloc] initWithIdentifier:name name:name];
    podcast.subscribed = YES;
    podcast.lastActivity = [NSDate dateWithTimeIntervalSinceReferenceDate:-86400.0 * days];
    return podcast;
}

/// A podcast that nobody follows.
static LWShelfPodcast *Unknown(NSString *name) {
    return [[LWShelfPodcast alloc] initWithIdentifier:name name:name];
}

/// Followed podcasts from "Show 100" on, the first being the most recently active.
static NSArray<LWShelfPodcast *> *Many(NSUInteger count) {
    let podcasts = [NSMutableArray<LWShelfPodcast *> array];
    for (NSUInteger i = 0; i < count; i++) {
        [podcasts addObject:Followed([NSString stringWithFormat:@"Show %lu", 100 + i], (NSInteger)i)];
    }
    return podcasts;
}

- (NSArray<NSString *> *)names {
    return [self.state.books valueForKey:@"name"];
}

// MARK: - Who stands in the shelf

- (void)testBooksStandInAlphabeticalOrderWhateverTheirCase {
    [self.state updatePodcasts:@[Followed(@"Wrint", 1), Followed(@"audiodump", 2), Followed(@"Ägypten", 3), Followed(@"Bahn", 0)]];

    XCTAssertEqualObjects(self.names, (@[@"Ägypten", @"audiodump", @"Bahn", @"Wrint"]));
}

- (void)testPodcastsNobodyFollowsStayOutEvenOnAir {
    let live = Unknown(@"Live");
    live.broadcast = LWShelfBroadcastLive;
    [self.state updatePodcasts:@[live, Followed(@"Mine", 0)]];

    XCTAssertEqualObjects(self.names, @[@"Mine"]);
}

- (void)testAPinnedPodcastStandsInTheShelfWithoutASubscription {
    let pinned = Unknown(@"Pinned");
    pinned.pinned = YES;
    [self.state updatePodcasts:@[pinned]];

    XCTAssertEqualObjects(self.names, @[@"Pinned"]);
}

- (void)testTheLatestActivityFillsTheRemainingPlaces {
    let podcasts = Many(200);
    podcasts[150].broadcast = LWShelfBroadcastSoon;
    podcasts[180].pinned = YES;
    [self.state updatePodcasts:podcasts];

    XCTAssertEqual(self.state.books.count, LWShelfCapacity);
    let names = [NSSet setWithArray:self.names];
    XCTAssertTrue([names containsObject:@"Show 250"], @"on air");
    XCTAssertTrue([names containsObject:@"Show 280"], @"pinned");
    XCTAssertTrue([names containsObject:@"Show 117"], @"the last of 18 by activity");
    XCTAssertFalse([names containsObject:@"Show 118"]);
}

- (void)testPodcastsOnAirComeBeforePinnedOnes {
    let podcasts = Many(40);
    for (NSUInteger i = 0; i < 20; i++) podcasts[i].pinned = YES;
    podcasts[30].broadcast = LWShelfBroadcastLive;
    [self.state updatePodcasts:podcasts];

    XCTAssertEqual(self.state.books.count, LWShelfCapacity);
    XCTAssertTrue([self.names containsObject:@"Show 130"]);
}

- (void)testNewEpisodesComeBeforeQuietPodcastsTheLatestFirst {
    let podcasts = Many(60);
    podcasts[59].broadcast = LWShelfBroadcastLive;
    podcasts[58].pinned = YES;
    for (NSUInteger i = 30; i < 55; i++) {
        podcasts[i].newEpisodes = 1;
        podcasts[i].latestEpisode = [NSDate dateWithTimeIntervalSinceReferenceDate:3600.0 * i];
    }
    [self.state updatePodcasts:podcasts];

    let expected = [NSMutableArray<NSString *> new];
    for (NSUInteger i = 37; i < 55; i++) [expected addObject:[NSString stringWithFormat:@"Show %lu", 100 + i]];
    [expected addObjectsFromArray:@[@"Show 158", @"Show 159"]];
    XCTAssertEqualObjects(self.names, expected);
}

- (void)testAnEpisodeCountsAsActivity {
    NSMutableArray<LWShelfPodcast *> *podcasts = [Many(20) mutableCopy];
    let heard = Followed(@"Aaa", 0);
    heard.lastActivity = nil;
    heard.latestEpisode = NSDate.date;
    [podcasts addObject:heard];
    [self.state updatePodcasts:podcasts];

    XCTAssertTrue([self.names containsObject:@"Aaa"]);
    XCTAssertFalse([self.names containsObject:@"Show 119"]);
}

- (void)testAPodcastWithoutKnownActivityComesLast {
    NSMutableArray<LWShelfPodcast *> *podcasts = [Many(20) mutableCopy];
    let silent = Followed(@"Aaa", 0);
    silent.lastActivity = nil;
    [podcasts insertObject:silent atIndex:0];
    [self.state updatePodcasts:podcasts];

    XCTAssertFalse([self.names containsObject:@"Aaa"]);
}

// MARK: - The end of a broadcast

- (void)testAnEndedBroadcastKeepsItsPlaceAndWidthUntilTheNextAction {
    let before = Many(30);
    before[25].broadcast = LWShelfBroadcastLive;
    [self.state updatePodcasts:before];
    [self.state updatePodcasts:Many(30)];

    let index = [self.names indexOfObject:@"Show 125"];
    XCTAssertNotEqual(index, NSNotFound);
    XCTAssertTrue([self.state isWide:self.state.books[index]]);
    XCTAssertEqual(self.state.books[index].broadcast, LWShelfBroadcastNone);

    [self.state togglePage:LWShelfPageToday];
    XCTAssertFalse([self.names containsObject:@"Show 125"]);
}

- (void)testAnActionElsewhereInTheWindowReleasesAnEndedBroadcast {
    let before = Many(30);
    before[25].broadcast = LWShelfBroadcastEnding;
    [self.state updatePodcasts:before];
    [self.state updatePodcasts:Many(30)];
    [self.state releaseEndedBroadcasts];

    XCTAssertFalse([self.names containsObject:@"Show 125"]);
}

- (void)testOnlyAudibleBroadcastsAreWide {
    let podcasts = Many(4);
    podcasts[0].broadcast = LWShelfBroadcastSoon;
    podcasts[1].broadcast = LWShelfBroadcastLive;
    podcasts[2].broadcast = LWShelfBroadcastBreak;
    podcasts[3].broadcast = LWShelfBroadcastEnding;
    [self.state updatePodcasts:podcasts];

    XCTAssertFalse([self.state isWide:podcasts[0]]);
    XCTAssertTrue([self.state isWide:podcasts[1]]);
    XCTAssertFalse([self.state isWide:podcasts[2]]);
    XCTAssertTrue([self.state isWide:podcasts[3]]);
}

// MARK: - What is open

- (void)testOnlyOneThingIsOpen {
    [self.state updatePodcasts:Many(3)];
    [self.state togglePage:LWShelfPageBrowse];
    XCTAssertEqual(self.state.openPage, LWShelfPageBrowse);

    [self.state toggleBook:@"Show 101"];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);
    XCTAssertEqualObjects(self.state.openBook.name, @"Show 101");

    [self.state togglePage:LWShelfPageToday];
    XCTAssertNil(self.state.openBook);
}

- (void)testASecondClickCloses {
    [self.state updatePodcasts:Many(3)];
    [self.state togglePage:LWShelfPageToday];
    [self.state togglePage:LWShelfPageToday];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);

    [self.state toggleBook:@"Show 101"];
    [self.state toggleBook:@"Show 101"];
    XCTAssertNil(self.state.openBook);
}

- (void)testEscapeClosesWhateverIsOpenAndThenHasNothingLeft {
    [self.state updatePodcasts:Many(3)];
    [self.state toggleBook:@"Show 100"];

    XCTAssertTrue([self.state closeOneLevel]);
    XCTAssertNil(self.state.openBook);
    XCTAssertFalse([self.state closeOneLevel]);
}

- (void)testAnUnknownPodcastOpensNothing {
    [self.state updatePodcasts:Many(3)];
    [self.state togglePage:LWShelfPageToday];
    [self.state toggleBook:@"nobody"];

    XCTAssertEqual(self.state.openPage, LWShelfPageToday);
}

// MARK: - Guests

- (void)testAPodcastFromOutsideStaysAsAGuestUntilSomethingElseOpens {
    [self.state updatePodcasts:[Many(20) arrayByAddingObject:Unknown(@"Guest")]];
    [self.state toggleBook:@"Guest"];
    XCTAssertEqual(self.state.books.count, LWShelfCapacity + 1);
    XCTAssertEqualObjects(self.names.firstObject, @"Guest");

    [self.state closeOneLevel];
    XCTAssertTrue([self.names containsObject:@"Guest"]);

    [self.state toggleBook:@"Show 100"];
    XCTAssertFalse([self.names containsObject:@"Guest"]);
}

- (void)testAnOpenBookStaysWhenItsPlaceIsNeeded {
    [self.state updatePodcasts:Many(21)];
    [self.state toggleBook:@"Show 119"];

    let podcasts = Many(21);
    podcasts[20].broadcast = LWShelfBroadcastLive;
    [self.state updatePodcasts:podcasts];

    XCTAssertEqualObjects(self.state.openBook.name, @"Show 119");
    XCTAssertTrue([self.names containsObject:@"Show 119"]);
    XCTAssertTrue([self.names containsObject:@"Show 120"]);
}

- (void)testAnOpenBookIsClosedWhenItsPodcastIsGone {
    [self.state updatePodcasts:Many(3)];
    [self.state toggleBook:@"Show 102"];
    [self.state updatePodcasts:Many(2)];

    XCTAssertNil(self.state.openBook);
}

- (void)testAnOpenBookShowsTheLatestValues {
    [self.state updatePodcasts:Many(3)];
    [self.state toggleBook:@"Show 102"];
    let podcasts = Many(3);
    podcasts[2].broadcast = LWShelfBroadcastLive;
    [self.state updatePodcasts:podcasts];

    XCTAssertEqual(self.state.openBook.broadcast, LWShelfBroadcastLive);
}

// MARK: - Suggestions

- (void)testSuggestionsStandInTheShelfUntilTheyEnd {
    let live = Unknown(@"Live");
    live.broadcast = LWShelfBroadcastLive;
    [self.state updatePodcasts:@[live, Unknown(@"Other"), Unknown(@"Quiet")]];
    self.state.suggestions = @[@"Quiet", @"Live", @"gone"];
    XCTAssertEqualObjects(self.names, (@[@"Live", @"Quiet"]));
    XCTAssertTrue([self.state isSuggestion:live]);
    XCTAssertFalse([self.state isWide:live], @"All suggestions are equally wide");

    live.subscribed = YES;
    [self.state updatePodcasts:@[live, Unknown(@"Other"), Unknown(@"Quiet")]];
    XCTAssertFalse([self.state isSuggestion:live]);
    self.state.suggestions = nil;
    XCTAssertEqualObjects(self.names, @[@"Live"]);
    XCTAssertTrue([self.state isWide:live]);
}

- (void)testWithSuggestionsClosingLeadsBackToToday {
    [self.state updatePodcasts:@[Unknown(@"Quiet")]];
    self.state.suggestions = @[@"Quiet"];
    [self.state toggleBook:@"Quiet"];
    XCTAssertTrue([self.state closeOneLevel]);
    XCTAssertEqual(self.state.openPage, LWShelfPageToday);
    XCTAssertFalse([self.state closeOneLevel], @"There is nothing below today");
    [self.state togglePage:LWShelfPageSearch];
    XCTAssertTrue([self.state closeOneLevel]);
    XCTAssertEqual(self.state.openPage, LWShelfPageToday);
}

// MARK: - The second sheet

- (LWShelfState *)stateWithTwoPodcasts {
    let state = LWShelfState.new;
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];
    for (NSString *identifier in @[@"a", @"b"]) {
        let podcast = [[LWShelfPodcast alloc] initWithIdentifier:identifier name:identifier];
        podcast.subscribed = YES;
        [podcasts addObject:podcast];
    }
    [state updatePodcasts:podcasts];
    return state;
}

- (void)testAnEpisodeIsALevelOfItsOwn {
    let state = self.stateWithTwoPodcasts;
    [state toggleEpisode:7];
    XCTAssertEqual(state.openEpisode, 0, @"Without a podcast there is no sheet.");
    [state toggleBook:@"a"];
    [state toggleEpisode:7];
    [state toggleEpisode:8];
    XCTAssertEqual(state.openEpisode, 8);
    XCTAssertTrue([state closeOneLevel]);
    XCTAssertEqual(state.openEpisode, 0);
    XCTAssertEqualObjects(state.openBook.identifier, @"a");
    XCTAssertTrue([state closeOneLevel]);
    XCTAssertNil(state.openBook);
    XCTAssertFalse([state closeOneLevel]);
}

- (void)testAnotherPodcastTakesTheEpisodeAway {
    let state = self.stateWithTwoPodcasts;
    [state openEpisode:7 ofPodcast:@"a"];
    [state openEpisode:8 ofPodcast:@"a"];
    XCTAssertEqualObjects(state.openBook.identifier, @"a");
    XCTAssertEqual(state.openEpisode, 8);
    [state toggleBook:@"b"];
    XCTAssertEqual(state.openEpisode, 0);
    [state openEpisode:9 ofPodcast:@"unknown"];
    XCTAssertEqual(state.openEpisode, 0);
}

- (void)testAnEpisodeFromAPageLeadsBackToItLevelByLevel {
    let state = self.stateWithTwoPodcasts;
    [state togglePage:LWShelfPageToday];
    [state openEpisode:7 ofPodcast:@"a"];
    XCTAssertEqual(state.pageBehind, LWShelfPageToday);
    XCTAssertTrue([state closeOneLevel]);
    XCTAssertEqualObjects(state.openBook.identifier, @"a");
    XCTAssertEqual(state.pageBehind, LWShelfPageToday);
    XCTAssertTrue([state closeOneLevel]);
    XCTAssertEqual(state.openPage, LWShelfPageToday);
    XCTAssertEqual(state.openEpisode, 0);
}

// MARK: - The way back

- (void)testABookFromAPageLeadsBackToIt {
    [self.state updatePodcasts:@[Followed(@"Mine", 0), Unknown(@"Found")]];
    for (LWShelfPage page = LWShelfPageToday; page <= LWShelfPageSearch; page++) {
        [self.state togglePage:page];
        [self.state openBookFromPage:@"Found"];
        XCTAssertEqualObjects(self.state.openBook.identifier, @"Found");
        XCTAssertEqual(self.state.openPage, LWShelfPageNone);
        XCTAssertEqual(self.state.pageBehind, page);

        XCTAssertTrue([self.state closeOneLevel]);
        XCTAssertNil(self.state.openBook);
        XCTAssertEqual(self.state.openPage, page);
        XCTAssertEqual(self.state.pageBehind, LWShelfPageNone);
        XCTAssertTrue([self.state closeOneLevel], @"The page is one more level");
        XCTAssertEqual(self.state.openPage, LWShelfPageNone);
    }
}

- (void)testPuttingABookBackLeadsToItsPageAsWell {
    [self.state updatePodcasts:@[Followed(@"Mine", 0)]];
    [self.state togglePage:LWShelfPageBrowse];
    [self.state openBookFromPage:@"Mine"];
    [self.state toggleBook:@"Mine"];
    XCTAssertEqual(self.state.openPage, LWShelfPageBrowse);
}

- (void)testGoingElsewhereForgetsTheWayBack {
    [self.state updatePodcasts:@[Followed(@"Mine", 0), Followed(@"Other", 1)]];
    [self.state togglePage:LWShelfPageBrowse];
    [self.state openBookFromPage:@"Mine"];
    [self.state toggleBook:@"Other"];
    XCTAssertEqual(self.state.pageBehind, LWShelfPageNone);
    [self.state closeOneLevel];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);

    [self.state togglePage:LWShelfPageBrowse];
    [self.state openBookFromPage:@"Mine"];
    [self.state togglePage:LWShelfPageToday];
    [self.state closeOneLevel];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);

    [self.state togglePage:LWShelfPageBrowse];
    [self.state openBookFromPage:@"Mine"];
    [self.state togglePage:LWShelfPageNone];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone, @"That closes everything");
    XCTAssertNil(self.state.openBook);
}

- (void)testABookFromTheShelfClosesAsBefore {
    [self.state updatePodcasts:@[Followed(@"Mine", 0)]];
    [self.state togglePage:LWShelfPageBrowse];
    [self.state toggleBook:@"Mine"];
    [self.state closeOneLevel];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);
}

- (void)testABookThatIsGoneLeadsBackToItsPage {
    [self.state updatePodcasts:@[Unknown(@"Found")]];
    [self.state togglePage:LWShelfPageBrowse];
    [self.state openBookFromPage:@"Found"];
    [self.state updatePodcasts:@[Followed(@"Mine", 0)]];
    XCTAssertEqual(self.state.openPage, LWShelfPageBrowse);
}

@end
