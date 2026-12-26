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

- (void)testAFeedCannotTakeOverAnotherPodcastByItsID {
    [self keep:[self feed:@"<title>Kaffee</title><podcast:guid>guid-1</podcast:guid>" episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] in:[self follow:@"https://example.com/feed"] at:@"https://example.com/feed"];
    NSString *evil = [self follow:@"https://evil.example/feed"];
    LWFeed *feed = [self feed:@"<title>Böse</title><podcast:guid>guid-1</podcast:guid>" episodes:@[@[@"1", @"Falsch", @"x.mp3", @1]]];
    XCTAssertEqualObjects([self keep:feed in:evil at:@"https://evil.example/feed"], evil);
    XCTAssertEqual(self.store.podcasts.count, 2u);
    XCTAssertEqualObjects([self titlesOf:@"guid-1"], @[@"Eins"]);
    XCTAssertEqualObjects([self.store stateOfFeed:evil].feed.host, @"evil.example");
}

- (void)testAMovedFeedKeepsItsAddressAndTakesNoOther {
    NSString *podcast = [self follow:@"https://example.com/feed"], *other = [self follow:@"https://example.org/new"];
    LWFeedState *state = LWFeedState.new;
    state.feed = [NSURL URLWithString:@"https://example.com/feed"];
    state.moved = [NSURL URLWithString:@"https://example.org/new"];
    [self.store keepFeed:[self feed:@"<title>P</title>" episodes:@[@[@"1", @"Eins", @"1.mp3", @1]]] ofPodcast:podcast state:state nextAt:NSDate.date];
    XCTAssertEqualObjects([self.store stateOfFeed:podcast].feed.absoluteString, @"https://example.com/feed");
    XCTAssertEqualObjects([self.store stateOfFeed:podcast].place.absoluteString, @"https://example.org/new");
    XCTAssertEqualObjects([self follow:@"https://example.org/new"], other);
    XCTAssertEqual(self.store.podcasts.count, 2u);
}

- (void)testALivePodcastWithAnotherFeedStaysTheSame {
    NSURL *first = [NSURL URLWithString:@"https://example.com/feed"], *second = [NSURL URLWithString:@"https://example.org/feed"];
    [self.store followRegistrations:@{@"live-1": first, @"live-2": first}];
    NSString *podcast = self.store.otherNames[@"live-1"];
    [self.store followRegistrations:@{@"live-1": second, @"live-2": second}];
    XCTAssertEqualObjects(self.store.otherNames[@"live-1"], podcast);
    XCTAssertEqualObjects(self.store.podcasts.firstObject.feed, second);
    XCTAssertEqual(self.store.podcasts.count, 1u);

    // Whoever still uses the feed keeps it.
    [self.store followRegistrations:@{@"live-1": first, @"live-2": second}];
    XCTAssertNotEqualObjects(self.store.otherNames[@"live-1"], podcast);
    XCTAssertEqualObjects(self.store.otherNames[@"live-2"], podcast);
    [self.store subscribeToFeed:second name:nil added:NULL];
    [self.store followRegistrations:@{@"live-2": [NSURL URLWithString:@"https://evil.example/feed"]}];
    XCTAssertEqualObjects([self.store stateOfFeed:podcast].feed, second, @"nobody else decides about what the listener follows");
}

- (void)testADatabaseOfANewerVersionStaysUntouched {
    [self follow:@"https://example.com/feed"];
    [self.store close];
    NSURL *file = [self.folder URLByAppendingPathComponent:@"Episodes.sqlite"];
    NSMutableArray *migrations = [LWEpisodeStore.migrations mutableCopy];
    [migrations addObject:@"CREATE TABLE later (x)"];
    [[LWDatabase databaseWithFile:file migrations:migrations error:nil] close];
    NSData *before = [NSData dataWithContentsOfURL:file];

    self.store = [[LWEpisodeStore alloc] initWithFolder:self.folder];
    XCTAssertFalse(self.store.isOpen);
    XCTAssertTrue(self.store.isNewer);
    XCTAssertNil(self.store.podcasts);
    XCTAssertNil([self.store takeFileSetAside]);
    XCTAssertEqualObjects([NSData dataWithContentsOfURL:file], before);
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

- (void)testAFeedThatFailsKeepsTheDateItWasReadLast {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    XCTAssertNil(self.store.podcasts.firstObject.updated);
    [self keep:[self feed:@"" episodes:@[]] in:podcast at:@"https://example.com/feed"];
    NSDate *updated = self.store.podcasts.firstObject.updated;
    XCTAssertEqualWithAccuracy(updated.timeIntervalSinceNow, 0, 5);
    [self.store noteFailure:podcast at:[NSDate dateWithTimeIntervalSinceNow:90000]];
    XCTAssertEqualObjects(self.store.podcasts.firstObject.updated, updated);
    XCTAssertEqual(self.store.podcasts.firstObject.failures, 1);
}

- (void)testAListKnowsTheFirstSentenceOfEachDescription {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    NSString *xml = @"<rss><channel><item><guid>1</guid><title>Eins</title><enclosure url='https://cdn.example.com/1.mp3'/><description>&lt;p&gt;Heute geht es um Kaffee. Und um Tee.&lt;/p&gt;&lt;p&gt;Mehr&lt;/p&gt;</description></item>"
                     "<item><guid>2</guid><title>Zwei</title><enclosure url='https://cdn.example.com/2.mp3'/></item></channel></rss>";
    [self keep:[LWFeed feedWithData:[xml dataUsingEncoding:NSUTF8StringEncoding] address:[NSURL URLWithString:@"https://example.com/feed"] error:nil] in:podcast at:@"https://example.com/feed"];
    NSMutableSet *summaries = [NSMutableSet setWithArray:[[self.store episodesOfPodcast:podcast] valueForKey:@"summary"]];
    XCTAssertEqualObjects(summaries, ([NSSet setWithObjects:@"Heute geht es um Kaffee.", @"", nil]));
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

// MARK: - What was listened to

- (void)testTheRuleForStartedAndHeard {
    LWEpisode *episode = LWEpisode.new;
    [episode takePosition:9 length:3600];
    XCTAssertEqual(episode.position, 0, @"a few seconds are no beginning");
    [episode takePosition:600 length:3600];
    XCTAssertEqual(episode.position, 600);
    XCTAssertEqual(episode.duration, 3600);
    XCTAssertFalse(episode.isHeard);
    [episode takePosition:3539 length:3600];
    XCTAssertFalse(episode.isHeard);
    [episode takePosition:3540 length:3600];
    XCTAssertTrue(episode.isHeard);
    XCTAssertEqual(episode.position, 0, @"the next time begins at the start");
    [episode takePosition:600 length:3600];
    XCTAssertTrue(episode.isHeard, @"heard stays heard");
    XCTAssertEqual(episode.position, 600);

    LWEpisode *jingle = LWEpisode.new;
    [jingle takePosition:30 length:40];
    XCTAssertFalse(jingle.isHeard, @"a short one is not heard before its last twentieth");
    [jingle takePosition:38 length:40];
    XCTAssertTrue(jingle.isHeard);

    LWEpisode *unknown = LWEpisode.new;
    unknown.duration = 1800;
    [unknown takePosition:1799 length:0];
    XCTAssertEqual(unknown.duration, 1800);
    XCTAssertFalse(unknown.isHeard, @"the feed may be wrong");
    XCTAssertEqual(unknown.position, 1799);
    for (NSNumber *odd in @[@NAN, @INFINITY, @(-5)]) {
        [episode takePosition:odd.doubleValue length:odd.doubleValue];
        XCTAssertEqual(episode.position, 0, @"%@", odd);
        XCTAssertEqual(episode.duration, 3600, @"%@", odd);
    }
}

- (void)testAPositionIsThereAfterTheNextStartAndAfterTheFeedHasChanged {
    NSString *podcast = [self follow:@"https://example.com/feed"], *address = @"https://example.com/feed";
    [self keep:[self feed:@"" episodes:@[@[@"2", @"Zwei", @"2.mp3", @2], @[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:address];
    NSArray<LWEpisode *> *episodes = [self.store episodesOfPodcast:podcast];
    [episodes[0] takePosition:700 length:3600];
    [episodes[1] takePosition:3599 length:3600];
    XCTAssertTrue([self.store keepListeningOf:episodes[0] at:NSDate.date]);
    XCTAssertTrue([self.store keepListeningOf:episodes[1] at:NSDate.date]);

    [self.store close];
    self.store = [[LWEpisodeStore alloc] initWithFolder:self.folder];
    [self keep:[self feed:@"<podcast:guid>g</podcast:guid>" episodes:@[@[@"neu-2", @"Zwei!", @"2.mp3", @2], @[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:address];
    episodes = [self.store episodesOfPodcast:podcast];
    XCTAssertEqualObjects([episodes valueForKey:@"position"], (@[@700, @0]));
    XCTAssertEqualObjects([episodes valueForKey:@"heard"], (@[@NO, @YES]));
    XCTAssertEqualObjects([episodes valueForKey:@"duration"], (@[@3600, @3600]));
    XCTAssertEqual([self.store episodeWithNumber:episodes[0].number].position, 700);
    XCTAssertFalse([self.store keepListeningOf:LWEpisode.new at:NSDate.date], @"there is no such episode");
}

- (void)testStartedEpisodesComeInTheOrderTheyWereHeard {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    [self keep:[self feed:@"" episodes:@[@[@"3", @"Drei", @"3.mp3", @3], @[@"2", @"Zwei", @"2.mp3", @2], @[@"1", @"Eins", @"1.mp3", @1]]] in:podcast at:@"https://example.com/feed"];
    NSArray<LWEpisode *> *episodes = [self.store episodesOfPodcast:podcast];
    NSArray *positions = @[@100, @200, @3600];
    [episodes enumerateObjectsUsingBlock:^(LWEpisode *episode, NSUInteger i, BOOL *stop) {
        [episode takePosition:[positions[i] doubleValue] length:3600];
        [self.store keepListeningOf:episode at:[NSDate dateWithTimeIntervalSince1970:1000 + i]];
    }];
    XCTAssertEqualObjects([[self.store startedEpisodesWithLimit:3] valueForKey:@"title"], (@[@"Zwei", @"Drei"]));
    XCTAssertEqual([self.store startedEpisodesWithLimit:1].count, 1u);
    [self.store unsubscribe:podcast];
    XCTAssertEqual([self.store startedEpisodesWithLimit:3].count, 0u);
}

- (void)testAPodcastKnowsItsNewEpisodesNobodyHasHeard {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    NSDateFormatter *formatter = NSDateFormatter.new;
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"dd MMM yyyy HH:mm:ss Z";
    NSMutableString *xml = [NSMutableString stringWithString:@"<rss><channel>"];
    for (NSNumber *days in @[@1, @13, @15]) {
        [xml appendFormat:@"<item><guid>%@</guid><title>Vor %@</title><enclosure url='https://cdn.example.com/%@.mp3'/><pubDate>%@</pubDate></item>", days, days, days,
                          [formatter stringFromDate:[NSDate dateWithTimeIntervalSinceNow:-days.doubleValue * 86400]]];
    }
    [xml appendString:@"</channel></rss>"];
    LWFeed *feed = [LWFeed feedWithData:[xml dataUsingEncoding:NSUTF8StringEncoding] address:[NSURL URLWithString:@"https://example.com/feed"] error:nil];
    [self keep:feed in:podcast at:@"https://example.com/feed"];
    XCTAssertEqual(self.store.podcasts.firstObject.unheard, 2u);
    XCTAssertEqualObjects(self.store.podcasts.firstObject.latestUnheard, @"Vor 1");

    LWEpisode *latest = [self.store episodesOfPodcast:podcast].firstObject;
    [latest takePosition:3600 length:3600];
    [self.store keepListeningOf:latest at:NSDate.date];
    XCTAssertEqual(self.store.podcasts.firstObject.unheard, 1u);
    XCTAssertEqualObjects(self.store.podcasts.firstObject.latestUnheard, @"Vor 13");
    XCTAssertEqualObjects([[self.store episodesSince:[NSDate dateWithTimeIntervalSinceNow:-LWNewEpisodeAge] limit:30] valueForKey:@"title"], @[@"Vor 13"]);
}

- (void)testAnArchiveWithoutDatesIsNotNew {
    NSString *podcast = [self follow:@"https://example.com/feed"];
    [self keep:[self feed:@"" episodes:@[@[@"2", @"Zwei", @"2.mp3", @0], @[@"1", @"Eins", @"1.mp3", @0]]] in:podcast at:@"https://example.com/feed"];
    XCTAssertEqual(self.store.podcasts.firstObject.unheard, 0u);
    XCTAssertNil(self.store.podcasts.firstObject.latestUnheard);
    XCTAssertEqual([self.store episodesSince:[NSDate dateWithTimeIntervalSinceNow:-LWNewEpisodeAge] limit:30].count, 0u);
}

- (void)testADatabaseFromBeforePositionsKeepsItsEpisodes {
    [self.store close];
    NSURL *folder = [self.folder URLByAppendingPathComponent:@"former"];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    LWDatabase *former = [LWDatabase databaseWithFile:[folder URLByAppendingPathComponent:@"Episodes.sqlite"] migrations:@[LWEpisodeStore.migrations.firstObject] error:nil];
    [former run:@"INSERT INTO podcast (id, feed, feed_key, name, subscribed) VALUES ('p', 'https://example.com/feed', 'example.com/feed', 'P', 1)" with:@[]];
    [former run:@"INSERT INTO episode (podcast, placed, digest, guid, title, duration, audio, audio_key, audio_bytes, persons, text)"
                 " VALUES ('p', 1, x'00', '1', 'Eins', 60, 'https://example.com/1.mp3', 'k', 0, '', '')" with:@[]];
    [former close];
    self.store = [[LWEpisodeStore alloc] initWithFolder:folder];
    LWEpisode *episode = [self.store episodesOfPodcast:@"p"].firstObject;
    XCTAssertEqualObjects(episode.title, @"Eins");
    XCTAssertEqual(episode.position, 0);
    XCTAssertFalse(episode.isHeard);
    XCTAssertNil(self.store.podcasts.firstObject.updated);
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
