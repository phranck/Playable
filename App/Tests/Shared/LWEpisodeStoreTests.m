//
//  LWEpisodeStoreTests.m
//  What stays when feeds change, move, break or lie.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWEpisodeStore.h"
#import "LWDatabase.h"
#import "LWPodcastID.h"

@interface LWEpisodeStoreTests : XCTestCase
@property (nonatomic, strong) NSURL *folder;
@property (nonatomic, strong) LWEpisodeStore *store;
@end

@implementation LWEpisodeStoreTests

- (void)setUp {
    [super setUp];
    NSURL *folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    self.folder = folder;
    [self addTeardownBlock:^{ [NSFileManager.defaultManager removeItemAtURL:folder error:nil]; }];
    self.store = [[LWEpisodeStore alloc] initWithFolder:folder];
}

- (void)tearDown {
    [self.store close];
    [super tearDown];
}

/// @param episodes Each with guid, title, file and day in June 2026. A day of 0 leaves the date out.
- (LWFeed *)feed:(NSString *)head episodes:(NSArray<NSArray *> *)episodes {
    NSMutableString *xml = [NSMutableString stringWithFormat:@"<rss xmlns:podcast='https://podcastindex.org/namespace/1.0'><channel>%@", head];
    for (NSArray *e in episodes) {
        NSString *date = [e[3] intValue] ? [NSString stringWithFormat:@"<pubDate>%@ Jun 2026 08:00:00 GMT</pubDate>", e[3]] : @"";
        [xml appendFormat:@"<item><guid>%@</guid><title>%@</title><enclosure url='https://cdn.example.com/%@'/>%@<description>Über %@</description></item>", e[0], e[1], e[2], date, e[1]];
    }
    [xml appendString:@"</channel></rss>"];
    return [LWFeed feedWithData:[xml dataUsingEncoding:NSUTF8StringEncoding] address:[NSURL URLWithString:@"https://example.com/feed"] error:nil];
}

- (NSString *)keep:(LWFeed *)feed in:(NSString *)podcast at:(NSString *)address {
    LWFeedState *state = LWFeedState.new;
    state.feed = [NSURL URLWithString:address];
    state.etag = @"1";
    return [self.store keepFeed:feed ofPodcast:podcast state:state nextAt:[NSDate dateWithTimeIntervalSinceNow:LWFeedInterval]];
}

- (NSString *)follow:(NSString *)address { return [self.store subscribeToFeed:[NSURL URLWithString:address] name:nil added:NULL]; }
- (NSArray<NSString *> *)titlesOf:(NSString *)podcast { return [[self.store episodesOfPodcast:podcast] valueForKey:@"title"]; }

- (void)testAFollowedPodcastAndItsEpisodesAreThereAfterTheNextStart {
    BOOL isAdded = NO;
    NSString *podcast = [self.store subscribeToFeed:[NSURL URLWithString:@"https://example.com/feed"] name:@"Vorläufig" added:&isAdded];
    XCTAssertTrue(isAdded);
    XCTAssertEqualObjects(podcast, LWPodcastID(nil, @"https://example.com/feed"));
    XCTAssertEqualObjects([self follow:@"http://example.com/feed/"], podcast, @"another spelling is the same feed");
    XCTAssertEqualObjects(self.store.podcasts.firstObject.name, @"Vorläufig");
    [self keep:[self feed:@"<title>P</title>" episodes:@[@[@"2", @"Zwei", @"2.mp3", @2], @[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:@"https://example.com/feed"];

    [self.store close];
    self.store = [[LWEpisodeStore alloc] initWithFolder:self.folder];
    XCTAssertEqual(self.store.podcasts.count, 1u);
    XCTAssertEqualObjects(self.store.podcasts.firstObject.name, @"P");
    XCTAssertTrue(self.store.podcasts.firstObject.isSubscribed);
    XCTAssertEqual(self.store.podcasts.firstObject.latest.timeIntervalSince1970, 1780387200);
    XCTAssertEqualObjects([self titlesOf:podcast], (@[@"Zwei", @"Eins"]));
    LWEpisode *episode = [self.store episodeWithNumber:[self.store episodesOfPodcast:podcast].firstObject.number];
    XCTAssertEqualObjects(episode.text, @"Über Zwei");
    XCTAssertEqualObjects(episode.podcastID, podcast);

    [self.store unsubscribe:podcast];
    XCTAssertEqual(self.store.podcasts.count, 0u);
    XCTAssertEqual([self titlesOf:podcast].count, 2u, @"the episodes stay");
}

- (void)testChangedVanishedAndReturningEpisodesKeepTheirNumber {
    NSString *podcast = [self follow:@"https://example.com/feed"], *address = @"https://example.com/feed";
    [self keep:[self feed:@"" episodes:@[@[@"2", @"Zwei", @"2.mp3", @2], @[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:address];
    NSArray *numbers = [[self.store episodesOfPodcast:podcast] valueForKey:@"number"];

    [self keep:[self feed:@"" episodes:@[@[@"3", @"Drei", @"3.mp3", @3], @[@"2", @"Zwei neu", @"2.mp3", @2]]] in:podcast at:address];
    NSArray<LWEpisode *> *episodes = [self.store episodesOfPodcast:podcast];
    XCTAssertEqualObjects([episodes valueForKey:@"title"], (@[@"Drei", @"Zwei neu", @"Eins"]));
    XCTAssertEqualObjects([episodes valueForKey:@"listed"], (@[@YES, @YES, @NO]));
    XCTAssertEqualObjects([[episodes subarrayWithRange:NSMakeRange(1, 2)] valueForKey:@"number"], numbers);

    [self keep:[self feed:@"" episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:address];
    XCTAssertTrue([self.store episodesOfPodcast:podcast].lastObject.isListed);
}

- (void)testAnEpisodeIsRecognizedByItsFileOrItsDateWhenItsGuidChanges {
    NSString *podcast = [self follow:@"https://example.com/feed"], *address = @"https://example.com/feed";
    [self keep:[self feed:@"" episodes:@[@[@"2", @"Zwei", @"2.mp3", @2], @[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:address];
    NSArray *numbers = [[self.store episodesOfPodcast:podcast] valueForKey:@"number"];
    [self keep:[self feed:@"" episodes:@[@[@"new-2", @"Zwei!", @"2.mp3", @2], @[@"new-1", @"Eins", @"other/1.mp3", @1]]] in:podcast at:address];
    XCTAssertEqualObjects([[self.store episodesOfPodcast:podcast] valueForKey:@"number"], numbers);
    XCTAssertEqualObjects([[self.store episodesOfPodcast:podcast] valueForKey:@"guid"], (@[@"new-2", @"new-1"]));
}

- (void)testAnEmptyOrBrokenFeedChangesNoEpisode {
    NSString *podcast = [self follow:@"https://example.com/feed"], *address = @"https://example.com/feed";
    [self keep:[self feed:@"<title>P</title>" episodes:@[@[@"2", @"Zwei", @"2.mp3", @2], @[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:address];
    [self keep:[self feed:@"" episodes:@[]] in:podcast at:address];
    NSString *broken = @"<rss><channel><item><guid>2</guid><title>Zwei</title><enclosure url='https://cdn.example.com/2.mp3'/></item><item>";
    [self keep:[LWFeed feedWithData:[broken dataUsingEncoding:NSUTF8StringEncoding] address:[NSURL URLWithString:address] error:nil] in:podcast at:address];
    XCTAssertEqualObjects([[self.store episodesOfPodcast:podcast] valueForKey:@"listed"], (@[@YES, @YES]));
    XCTAssertEqualObjects(self.store.podcasts.firstObject.name, @"P");
}

- (void)testAnEpisodeWithoutADateStandsBesideItsNeighbor {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    [self keep:[self feed:@"" episodes:@[@[@"3", @"Drei", @"3.mp3", @3], @[@"2", @"Zwei", @"2.mp3", @0], @[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:@"https://example.com/feed"];
    XCTAssertEqualObjects([self titlesOf:podcast], (@[@"Drei", @"Zwei", @"Eins"]));
}

- (void)testThePodcastTakesTheIDOfItsFeedAndIsStillFoundUnderTheFormerOne {
    NSString *former = [self follow:@"https://example.com/feed"];
    NSString *podcast = [self keep:[self feed:@"<title>P</title><podcast:guid>GUID-1</podcast:guid>" episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] in:former at:@"https://example.com/feed"];
    XCTAssertEqualObjects(podcast, @"guid-1");
    XCTAssertEqualObjects(self.store.otherNames[former], podcast);
    XCTAssertEqual([self titlesOf:former].count, 1u);
    XCTAssertEqualObjects([self follow:@"https://example.com/feed"], podcast);
}

- (void)testTwoAddressesOfOnePodcastBecomeOne {
    NSString *head = @"<title>Kaffee</title><podcast:guid>guid-1</podcast:guid>";
    [self keep:[self feed:head episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] in:[self follow:@"https://example.com/feed"] at:@"https://example.com/feed"];
    NSString *second = [self follow:@"https://example.org/other"];
    XCTAssertEqual(self.store.podcasts.count, 2u);
    NSString *podcast = [self keep:[self feed:head episodes:@[@[@"2", @"Zwei", @"2.mp3", @2], @[@"1", @"Eins", @"1.mp3", @1]]] in:second at:@"https://example.org/other"];
    XCTAssertEqualObjects(podcast, @"guid-1");
    XCTAssertEqual(self.store.podcasts.count, 1u);
    XCTAssertEqualObjects(self.store.podcasts.firstObject.feed.absoluteString, @"https://example.com/feed", @"the address that works stays");
    XCTAssertEqualObjects([self titlesOf:second], (@[@"Zwei", @"Eins"]));
    XCTAssertEqualObjects([self follow:@"https://example.org/other"], @"guid-1");
}

- (void)testAPodcastWhoseAddressIsDeadTakesTheNewOne {
    NSString *head = @"<title>Kaffee</title><podcast:guid>guid-1</podcast:guid>";
    NSString *first = [self keep:[self feed:head episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] in:[self follow:@"https://example.com/feed"] at:@"https://example.com/feed"];
    for (int i = 0; i < 3; i++) [self.store noteFailure:first at:NSDate.date];
    [self keep:[self feed:head episodes:@[]] in:[self follow:@"https://example.org/other"] at:@"https://example.org/other"];
    XCTAssertEqualObjects(self.store.podcasts.firstObject.feed.absoluteString, @"https://example.org/other");
    XCTAssertEqual(self.store.podcasts.firstObject.failures, 0);
}

- (void)testAFeedCannotTakeOverAnotherPodcastByItsID {
    [self keep:[self feed:@"<title>Kaffee</title><podcast:guid>guid-1</podcast:guid>" episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] in:[self follow:@"https://example.com/feed"] at:@"https://example.com/feed"];
    NSString *evil = [self follow:@"https://evil.example/feed"];
    LWFeed *feed = [self feed:@"<title>Böse</title><podcast:guid>guid-1</podcast:guid>" episodes:@[@[@"1", @"Falsch", @"x.mp3", @1]]];
    XCTAssertEqualObjects([self keep:feed in:evil at:@"https://evil.example/feed"], evil);
    XCTAssertEqual(self.store.podcasts.count, 2u);
    XCTAssertEqualObjects([self titlesOf:@"guid-1"], @[@"Eins"]);
    XCTAssertEqualObjects([self.store stateOfFeed:evil].feed.host, @"evil.example");
}

- (void)testAMovedFeedKeepsItsPodcastAndJoinsTheOneThatIsThereAlready {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    [self keep:[self feed:@"<title>P</title>" episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:@"https://example.org/new"];
    XCTAssertEqualObjects([self.store stateOfFeed:podcast].feed.absoluteString, @"https://example.org/new");
    XCTAssertEqualObjects([self follow:@"https://example.org/new"], podcast);
    XCTAssertEqualObjects([self follow:@"https://example.com/feed"], podcast);

    NSString *third = [self follow:@"https://example.net/third"];
    LWFeedState *state = LWFeedState.new;
    state.feed = [NSURL URLWithString:@"https://example.org/new"];
    [self.store noteUnchanged:third state:state nextAt:NSDate.date];
    XCTAssertEqual(self.store.podcasts.count, 1u);
    XCTAssertEqual([self titlesOf:third].count, 1u);
}

- (void)testAFeedIsDueAfterHalfAnHourAndLaterAfterEveryFailure {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    NSDate *now = NSDate.date;
    XCTAssertEqualObjects([self.store podcastsDueAt:now], @[podcast]);
    [self keep:[self feed:@"" episodes:@[]] in:podcast at:@"https://example.com/feed"];
    XCTAssertEqualObjects([self.store podcastsDueAt:[now dateByAddingTimeInterval:29 * 60]], @[]);
    XCTAssertEqualObjects([self.store podcastsDueAt:[now dateByAddingTimeInterval:31 * 60]], @[podcast]);
    NSArray *hours = @[@1, @2, @4, @8, @16, @24, @24];
    for (NSNumber *wait in hours) {
        [self.store noteFailure:podcast at:now];
        XCTAssertEqual([self.store podcastsDueAt:[now dateByAddingTimeInterval:wait.doubleValue * 3600 - 1]].count, 0u, @"%@", wait);
        XCTAssertEqual([self.store podcastsDueAt:[now dateByAddingTimeInterval:wait.doubleValue * 3600 + 1]].count, 1u, @"%@", wait);
    }
}

- (void)testLivePodcastsAreReadWithoutBeingFollowedHere {
    [self.store followRegistrations:@{@"live-1": [NSURL URLWithString:@"https://example.com/feed"], @"live-2": [NSURL URLWithString:@"https://example.org/feed"]}];
    XCTAssertEqual(self.store.podcasts.count, 2u);
    XCTAssertEqual([self.store podcastsDueAt:NSDate.date].count, 2u);
    NSString *podcast = self.store.otherNames[@"live-1"];
    XCTAssertEqualObjects(podcast, LWPodcastID(nil, @"https://example.com/feed"));
    [self keep:[self feed:@"<podcast:guid>g</podcast:guid>" episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:@"https://example.com/feed"];
    XCTAssertEqualObjects(self.store.otherNames[@"live-1"], @"g");
    XCTAssertEqual([self titlesOf:@"live-1"].count, 1u);

    [self.store followRegistrations:@{@"live-1": [NSURL URLWithString:@"https://example.com/feed"]}];
    XCTAssertEqual(self.store.podcasts.count, 1u);
    XCTAssertFalse(self.store.podcasts.firstObject.isSubscribed);
}

- (void)testSearchFindsBeginningsOfWordsAndTheTitleFirst {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    [self keep:[self feed:@"" episodes:@[@[@"1", @"Kaffee kochen", @"1.mp3", @1], @[@"2", @"Größe zählt", @"2.mp3", @2], @[@"3", @"Tee", @"3.mp3", @3]]] in:podcast at:@"https://example.com/feed"];
    NSArray *(^find)(NSString *) = ^(NSString *text) { return [[self.store episodesMatching:text limit:10] valueForKey:@"title"]; };
    XCTAssertEqualObjects(find(@"kaf"), @[@"Kaffee kochen"]);
    XCTAssertEqualObjects(find(@"grosse"), @[]);
    XCTAssertEqualObjects(find(@"große zahl"), @[@"Größe zählt"]);
    XCTAssertEqual(find(@"über").count, 3u, @"the description counts as well");
    for (NSString *text in @[@"", @"\"", @"AND OR NOT (", @"title:kaffee*", @"'; DROP TABLE episode; --"]) XCTAssertNoThrow(find(text));
    XCTAssertEqual([self titlesOf:podcast].count, 3u);

    [self keep:[self feed:@"" episodes:@[@[@"1", @"Milch", @"1.mp3", @1]]] in:podcast at:@"https://example.com/feed"];
    XCTAssertEqualObjects(find(@"kaffee"), @[], @"the former title is forgotten");
    XCTAssertEqualObjects([[self.store episodesSince:[NSDate dateWithTimeIntervalSince1970:1780380000] limit:1] valueForKey:@"title"], @[@"Tee"]);
    [self.store unsubscribe:podcast];
    XCTAssertEqualObjects(find(@"milch"), @[]);
}

- (void)testADamagedDatabaseIsPutAsideAndReplaced {
    [self follow:@"https://example.com/feed"];
    [self.store close];
    NSURL *file = [self.folder URLByAppendingPathComponent:@"Episodes.sqlite"];
    [[@"" stringByPaddingToLength:20000 withString:@"damage" startingAtIndex:0] writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    self.store = [[LWEpisodeStore alloc] initWithFolder:self.folder];
    XCTAssertTrue(self.store.isOpen);
    NSURL *aside = [self.store takeFileSetAside];
    XCTAssertEqual([NSData dataWithContentsOfURL:aside].length, 20000u);
    XCTAssertNil([self.store takeFileSetAside]);
    XCTAssertNotNil([self follow:@"https://example.com/feed"]);
}

- (void)testDamageWhilstRunningKeepsTheSubscriptions {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    NSMutableArray *many = NSMutableArray.new;
    for (int i = 0; i < 3000; i++) [many addObject:@[@(i), [NSString stringWithFormat:@"Folge %d", i], [NSString stringWithFormat:@"%d.mp3", i], @1]];
    [self keep:[self feed:@"" episodes:many] in:podcast at:@"https://example.com/feed"];
    NSArray *known = self.store.podcasts;
    [self.store close];

    NSURL *file = [self.folder URLByAppendingPathComponent:@"Episodes.sqlite"];
    NSMutableData *data = [NSMutableData dataWithContentsOfURL:file];
    // The first pages with the tables stay, so the file opens.
    for (NSUInteger place = 40 * 4096; place + 4096 <= data.length; place += 4096) memset((char *)data.mutableBytes + place, 0x5A, 4096);
    [data writeToURL:file atomically:YES];
    self.store = [[LWEpisodeStore alloc] initWithFolder:self.folder];
    XCTAssertTrue(self.store.isOpen);
    [self.store episodesOfPodcast:podcast];
    XCTAssertTrue([self.store repairWithPodcasts:known]);
    XCTAssertFalse([self.store repairWithPodcasts:known]);
    XCTAssertNotNil([self.store takeFileSetAside]);
    XCTAssertEqualObjects(self.store.podcasts.firstObject.identifier, podcast);
}

- (void)testWithoutADatabaseEverythingIsEmptyAndNothingBreaks {
    NSURL *file = [self.folder URLByAppendingPathComponent:@"plain"];
    [@"" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    LWEpisodeStore *store = [[LWEpisodeStore alloc] initWithFolder:file];
    XCTAssertFalse(store.isOpen);
    XCTAssertNil([store subscribeToFeed:[NSURL URLWithString:@"https://example.com/feed"] name:nil added:NULL]);
    XCTAssertEqual(store.podcasts.count, 0u);
    XCTAssertEqual([store episodesMatching:@"x" limit:1].count, 0u);
    [store unsubscribe:@"x"];
}

@end
