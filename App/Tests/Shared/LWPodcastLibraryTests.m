//
//  LWPodcastLibraryTests.m
//  Feeds are read, told and found again without anybody waiting for them.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWDatabase.h"
#import "LWEpisodeStore.h"
#import "LWPodcastLibrary.h"
#import "LWTestServer.h"
#import "LWWebLoader.h"

@interface LWPodcastLibraryTests : XCTestCase
@property (nonatomic, strong) NSURL *folder;
@property (nonatomic, strong) LWPodcastLibrary *library;
@end

@implementation LWPodcastLibraryTests

- (void)setUp {
    [super setUp];
    NSURL *folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    self.folder = folder;
    [self addTeardownBlock:^{ [NSFileManager.defaultManager removeItemAtURL:folder error:nil]; }];
    self.library = [self openLibrary];
}

- (void)tearDown {
    [self.library close];
    LWTestServer.handler = nil;
    [super tearDown];
}

- (LWPodcastLibrary *)openLibrary {
    LWWebLoader *loader = [[LWWebLoader alloc] initWithConfiguration:LWTestServer.configuration isLocal:^BOOL(NSString *host) { return NO; }];
    LWPodcastLibrary *library = [[LWPodcastLibrary alloc] initWithFolder:self.folder loader:loader];
    [self waitUntil:^{ return library.isLoaded; }];
    return library;
}

/// Waits as long as a busy Mac may need, because the library works with low priority. Whatever is there goes on at once.
- (void)waitUntil:(BOOL (^)(void))condition {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:60];
    while (!condition() && end.timeIntervalSinceNow > 0) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    XCTAssertTrue(condition());
}

+ (NSString *)feed:(NSString *)title head:(NSString *)head episodes:(NSUInteger)count {
    NSMutableString *xml = [NSMutableString stringWithFormat:@"<rss xmlns:podcast='https://podcastindex.org/namespace/1.0' xmlns:itunes='http://www.itunes.com/dtds/podcast-1.0.dtd'>"
                            "<channel><title>%@</title>%@", title, head];
    for (NSUInteger i = count; i > 0; i--) {
        [xml appendFormat:@"<item><guid>%@-%lu</guid><title>Folge %lu</title><enclosure url='https://cdn.example.com/%@/%lu.mp3'/><description>Text</description></item>",
                          title, (unsigned long)i, (unsigned long)i, title, (unsigned long)i];
    }
    return [xml stringByAppendingString:@"</channel></rss>"];
}

- (void)serve:(NSDictionary<NSString *, LWTestAnswer *> *)answers { LWTestServer.handler = ^(NSURLRequest *request) { return answers[request.URL.absoluteString]; }; }

- (LWFeedReference *)reference:(NSString *)address { return [[LWFeedReference alloc] initWithAddress:[NSURL URLWithString:address] name:@"Vorläufig"]; }

- (LWSubscribeResult *)subscribe:(NSArray<NSString *> *)addresses {
    NSMutableArray *references = NSMutableArray.new;
    for (NSString *address in addresses) [references addObject:[self reference:address]];
    __block LWSubscribeResult *result = nil;
    [self.library subscribeToFeeds:references progress:nil completion:^(LWSubscribeResult *answer) {
        XCTAssertTrue(NSThread.isMainThread);
        result = answer;
    }];
    [self waitUntil:^BOOL { return result != nil; }];
    return result;
}

- (NSArray<LWEpisode *> *)episodesOf:(NSString *)podcast {
    __block NSArray *episodes = nil;
    [self.library loadEpisodesOfPodcast:podcast completion:^(NSArray<LWEpisode *> *answer) { episodes = answer; }];
    [self waitUntil:^BOOL { return episodes != nil; }];
    return episodes;
}

/// Lets every feed be due, as if half an hour had passed.
- (void)letTimePass {
    [self.library close];
    // The database closes on its own queue.
    __block BOOL isClosed = NO;
    [self.library loadEpisode:0 completion:^(LWEpisode *episode) { isClosed = YES; }];
    [self waitUntil:^{ return isClosed; }];
    LWEpisodeStore *store = [[LWEpisodeStore alloc] initWithFolder:self.folder];
    for (LWLibraryPodcast *podcast in store.podcasts) [store noteUnchanged:podcast.identifier state:[store stateOfFeed:podcast.identifier] nextAt:NSDate.distantPast];
    [store close];
    self.library = [self openLibrary];
}

- (void)testAFollowedPodcastIsThereBeforeTheAnswerAndAfterTheNextStart {
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"" episodes:3]]}];
    LWSubscribeResult *result = [self subscribe:@[@"https://a.example/feed"]];
    XCTAssertEqual(result.added, 1u);
    LWLibraryPodcast *podcast = self.library.podcasts.firstObject;
    XCTAssertEqualObjects(podcast.name, @"A");
    XCTAssertTrue(podcast.isSubscribed);
    XCTAssertEqual([self episodesOf:podcast.identifier].count, 3u);

    [self letTimePass];
    XCTAssertEqualObjects(self.library.podcasts.firstObject.identifier, podcast.identifier);
    XCTAssertEqual([self subscribe:@[@"http://a.example/feed/"]].known, 1u);
}

- (void)testOnlyWhatIsNoPodcastIsRefused {
    LWTestAnswer *silent = LWTestAnswer.new;
    silent.error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    [self serve:@{@"https://a.example/page": [LWTestAnswer answerWithStatus:200 headers:nil body:@"<html><body/></html>"], @"https://b.example/feed": silent}];
    LWSubscribeResult *result = [self subscribe:@[@"https://a.example/page", @"https://b.example/feed"]];
    XCTAssertEqual(result.added, 1u);
    XCTAssertEqualObjects([result.refused.firstObject address].host, @"a.example");
    XCTAssertEqual(result.error.code, LWFeedErrorNoPodcast);
    XCTAssertEqualObjects(self.library.podcasts.firstObject.name, @"Vorläufig");
}

- (void)testTwoAddressesStayTwoPodcastsBecauseAnybodyCanWriteAnID {
    NSString *body = [self.class feed:@"A" head:@"<podcast:guid>917393e3-1b1e-5cef-ace4-edaa54e1f810</podcast:guid>" episodes:2];
    LWTestAnswer *answer = [LWTestAnswer answerWithStatus:200 headers:nil body:body];
    [self serve:@{@"https://a.example/feed": answer, @"https://b.example/feed": answer}];
    [self subscribe:@[@"https://a.example/feed"]];
    NSArray *numbers = [[self episodesOf:@"917393e3-1b1e-5cef-ace4-edaa54e1f810"] valueForKey:@"number"];
    XCTAssertEqual([self subscribe:@[@"https://b.example/feed"]].added, 1u);
    XCTAssertEqual(self.library.podcasts.count, 2u);
    XCTAssertEqualObjects([[self episodesOf:@"917393e3-1b1e-5cef-ace4-edaa54e1f810"] valueForKey:@"number"], numbers);
}

- (void)testADueFeedIsAskedOnlyForWhatHasChanged {
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:@{@"ETag": @"\"1\""} body:[self.class feed:@"A" head:@"" episodes:3]]}];
    [self subscribe:@[@"https://a.example/feed"]];
    [self.library refresh];
    XCTAssertEqual([self episodesOf:self.library.podcasts.firstObject.identifier].count, 3u);
    XCTAssertEqual(LWTestServer.requests.count, 1u, @"it is not due yet");

    [self letTimePass];
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:304 headers:nil body:nil]}];
    [self.library refresh];
    [self waitUntil:^BOOL { return LWTestServer.requests.count == 1; }];
    XCTAssertEqualObjects([LWTestServer.requests.firstObject valueForHTTPHeaderField:@"If-None-Match"], @"\"1\"");
    XCTAssertEqual([self episodesOf:self.library.podcasts.firstObject.identifier].count, 3u);
}

- (void)testAPositionIsToldAtOnceAndStillKnownAfterTheNextStart {
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"" episodes:2]]}];
    [self subscribe:@[@"https://a.example/feed"]];
    NSString *podcast = self.library.podcasts.firstObject.identifier;
    LWEpisode *episode = [self episodesOf:podcast].firstObject;
    __block LWEpisode *told = nil;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:LWPodcastLibraryDidNoteListeningNotification object:self.library queue:nil
                                                              usingBlock:^(NSNotification *note) { told = note.userInfo[LWPodcastLibraryEpisodeKey]; }];
    [self.library notePosition:700 length:3600 ofEpisode:episode];
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    XCTAssertEqual(told.number, episode.number);
    XCTAssertEqual(told.position, 700);
    XCTAssertEqual(episode.position, 700, @"whoever holds the episode sees it as well");

    __block NSArray<LWEpisode *> *started = nil;
    [self.library loadStartedEpisodesWithLimit:3 completion:^(NSArray<LWEpisode *> *answer) { started = answer; }];
    [self waitUntil:^BOOL { return started != nil; }];
    XCTAssertEqualObjects([started valueForKey:@"number"], @[@(episode.number)]);

    // Nothing is waited for, as at the end of the app.
    [self.library notePosition:900 length:3600 ofEpisode:episode];
    [self.library finishStoring];
    LWEpisodeStore *store = [[LWEpisodeStore alloc] initWithFolder:self.folder];
    XCTAssertEqual([store episodeWithNumber:episode.number].position, 900);
    [store close];
}

- (void)testAHeardEpisodeIsNoLongerCountedAsNew {
    NSDateFormatter *formatter = NSDateFormatter.new;
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"dd MMM yyyy HH:mm:ss Z";
    NSString *body = [NSString stringWithFormat:@"<rss><channel><title>A</title><item><guid>1</guid><title>Eins</title><enclosure url='https://cdn.example.com/1.mp3'/><pubDate>%@</pubDate></item></channel></rss>",
                      [formatter stringFromDate:[NSDate dateWithTimeIntervalSinceNow:-3600]]];
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:body]}];
    [self subscribe:@[@"https://a.example/feed"]];
    XCTAssertEqual(self.library.podcasts.firstObject.unheard, 1u);
    [self.library notePosition:3600 length:3600 ofEpisode:[self episodesOf:self.library.podcasts.firstObject.identifier].firstObject];
    [self waitUntil:^BOOL { return self.library.podcasts.firstObject.unheard == 0; }];
}

- (void)testABrokenFeedKeepsItsEpisodesAndIsLeftAloneForLonger {
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"" episodes:3]]}];
    [self subscribe:@[@"https://a.example/feed"]];
    [self letTimePass];
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:500 headers:nil body:nil]}];
    [self.library refresh];
    [self waitUntil:^BOOL { return self.library.podcasts.firstObject.failures == 1; }];
    XCTAssertEqual([self episodesOf:self.library.podcasts.firstObject.identifier].count, 3u);
}

- (void)testAFeedThatSaysItHasMovedIsReadAtItsNewPlace {
    NSString *head = @"<itunes:new-feed-url>https://b.example/feed</itunes:new-feed-url>";
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:head episodes:1]],
                  @"https://b.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:head episodes:2]]}];
    [self subscribe:@[@"https://a.example/feed"]];
    XCTAssertEqualObjects(self.library.podcasts.firstObject.feed.host, @"a.example", @"the old place is kept");
    XCTAssertEqual([self episodesOf:self.library.podcasts.firstObject.identifier].count, 2u);
    XCTAssertEqual([self subscribe:@[@"https://a.example/feed"]].known, 1u);
}

- (void)testAMovedFeedThatIsNotThereStaysWhereItIs {
    NSString *head = @"<itunes:new-feed-url>https://b.example/feed</itunes:new-feed-url>";
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:head episodes:1]]}];
    [self subscribe:@[@"https://a.example/feed"]];
    XCTAssertEqualObjects(self.library.podcasts.firstObject.feed.host, @"a.example");
}

- (void)testManyFeedsAreCountedAndCanBeCalledOff {
    LWTestServer.handler = ^(NSURLRequest *request) {
        LWTestAnswer *answer = [LWTestAnswer answerWithStatus:200 headers:nil body:[LWPodcastLibraryTests feed:request.URL.host head:@"" episodes:1]];
        answer.delay = 0.02;
        return answer;
    };
    NSMutableArray *references = NSMutableArray.new;
    for (int i = 0; i < 200; i++) [references addObject:[self reference:[NSString stringWithFormat:@"https://p%d.example/feed", i]]];
    __block NSUInteger last = 0;
    __block LWSubscribeResult *result = nil;
    __block dispatch_block_t cancel = nil;
    cancel = [self.library subscribeToFeeds:references progress:^(NSUInteger done) {
        XCTAssertEqual(done, last + 1);
        last = done;
        if (done == 10) cancel();
    } completion:^(LWSubscribeResult *answer) {
        XCTAssertNil(result);
        result = answer;
    }];
    [self waitUntil:^BOOL { return result != nil; }];
    XCTAssertTrue(result.isCancelled);
    XCTAssertGreaterThanOrEqual(result.added, 10u);
    XCTAssertLessThan(result.added, 100u);
    XCTAssertEqual(self.library.podcasts.count, result.added);
}

- (void)testTheFeedsOfTheAccountAreReadAndFoundByTheirRegistration {
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"" episodes:3]]}];
    [self.library followRegistrations:@{@"channel": [NSURL URLWithString:@"https://a.example/feed"], @"other": [NSURL URLWithString:@"file:///etc/hosts"]}];
    [self.library refresh];
    [self waitUntil:^BOOL { return [[self.library podcastWithID:@"channel"].name isEqualToString:@"A"]; }];
    XCTAssertFalse([self.library podcastWithID:@"channel"].isSubscribed);
    XCTAssertEqual([self episodesOf:@"channel"].count, 3u);
    XCTAssertEqual(self.library.podcasts.count, 1u);
}

- (void)testADamagedFileIsPutAsideAndWhoWasFollowedStays {
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"" episodes:3]]}];
    [self subscribe:@[@"https://a.example/feed"]];
    [self letTimePass];
    [self.library close];
    [self episodesOf:@""];
    NSData *noise = [@"This is no database, and it never was one." dataUsingEncoding:NSUTF8StringEncoding];
    [noise writeToURL:[self.folder URLByAppendingPathComponent:@"Episodes.sqlite"] atomically:YES];

    self.library = [self openLibrary];
    XCTAssertEqualObjects([NSData dataWithContentsOfURL:self.library.damagedFile], noise);
    XCTAssertEqualObjects(self.library.podcasts.firstObject.name, @"A");
    [self.library refresh];
    [self waitUntil:^BOOL { return self.library.podcasts.firstObject.latest != nil; }];
    XCTAssertEqual([self episodesOf:self.library.podcasts.firstObject.identifier].count, 3u);
}

- (void)testAnEpisodeIsFoundAndReadCompletely {
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"" episodes:3]]}];
    [self subscribe:@[@"https://a.example/feed"]];
    __block LWEpisode *full = nil;
    [self.library findEpisodes:@"folge 2" limit:10 completion:^(NSArray<LWEpisode *> *episodes) {
        XCTAssertEqualObjects([episodes valueForKey:@"title"], @[@"Folge 2"]);
        [self.library loadEpisode:episodes.firstObject.number completion:^(LWEpisode *episode) { full = episode; }];
    }];
    [self waitUntil:^BOOL { return full != nil; }];
    XCTAssertEqualObjects(full.text, @"Text");
}

// MARK: - Damage

- (NSURL *)database { return [self.folder URLByAppendingPathComponent:@"Episodes.sqlite"]; }

- (void)closeLibrary {
    [self.library close];
    [self episodesOf:@""];
}

/// Overwrites pages of the closed database.
/// @param isHit Receives the number of the page, from 0 on, and its first byte, which tells its kind.
- (void)damagePages:(BOOL (^)(NSUInteger page, uint8_t kind))isHit {
    NSMutableData *data = [NSMutableData dataWithContentsOfURL:self.database];
    uint8_t *bytes = data.mutableBytes;
    for (NSUInteger page = 0; (page + 1) * 4096 <= data.length; page++) if (isHit(page, bytes[page * 4096])) memset(bytes + page * 4096, 0x5A, 4096);
    [data writeToURL:self.database atomically:YES];
}

- (NSArray<NSString *> *)followedHosts {
    NSArray *followed = [self.library.podcasts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"subscribed = YES"]];
    return [[followed valueForKeyPath:@"feed.host"] sortedArrayUsingSelector:@selector(compare:)];
}

- (NSArray<NSString *> *)followFive {
    LWTestServer.handler = ^(NSURLRequest *request) {
        return [LWTestAnswer answerWithStatus:200 headers:nil body:[LWPodcastLibraryTests feed:request.URL.host head:@"" episodes:2]];
    };
    NSArray *hosts = @[@"a.example", @"b.example", @"c.example", @"d.example", @"e.example"];
    NSMutableArray *addresses = NSMutableArray.new;
    for (NSString *host in hosts) [addresses addObject:[NSString stringWithFormat:@"https://%@/feed", host]];
    [self subscribe:addresses];
    XCTAssertEqualObjects(self.followedHosts, hosts);
    return hosts;
}

- (void)testDamageBehindTheFirstPageLosesNoSubscription {
    NSArray *hosts = [self followFive];
    [self closeLibrary];
    [self damagePages:^BOOL(NSUInteger page, uint8_t kind) { return page > 0; }];
    self.library = [self openLibrary];
    XCTAssertEqualObjects(self.followedHosts, hosts);
    XCTAssertNotNil(self.library.damagedFile);

    [self closeLibrary];
    self.library = [self openLibrary];
    XCTAssertEqualObjects(self.followedHosts, hosts);
}

- (void)testALostDatabaseBringsTheSubscriptionsBackWithTheirIDs {
    NSString *body = [self.class feed:@"A" head:@"<podcast:guid>guid-1</podcast:guid>" episodes:2];
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:body]}];
    [self subscribe:@[@"https://a.example/feed"]];
    [self closeLibrary];
    for (NSString *end in @[@"", @"-wal", @"-shm"]) [NSFileManager.defaultManager removeItemAtPath:[self.database.path stringByAppendingString:end] error:nil];
    self.library = [self openLibrary];
    XCTAssertEqualObjects(self.followedHosts, @[@"a.example"]);
    XCTAssertEqualObjects(self.library.podcasts.firstObject.identifier, @"guid-1");
}

- (void)testAListThatCannotBeReadIsReplacedByTheOneBefore {
    LWTestServer.handler = ^(NSURLRequest *request) {
        return [LWTestAnswer answerWithStatus:200 headers:nil body:[LWPodcastLibraryTests feed:request.URL.host head:@"" episodes:1]];
    };
    [self subscribe:@[@"https://a.example/feed"]];
    [self subscribe:@[@"https://b.example/feed"]];
    [self closeLibrary];
    NSData *noise = [@"noise" dataUsingEncoding:NSUTF8StringEncoding];
    [noise writeToURL:[self.folder URLByAppendingPathComponent:@"Subscriptions.plist"] atomically:YES];
    [noise writeToURL:self.database atomically:YES];
    self.library = [self openLibrary];
    XCTAssertTrue([self.followedHosts containsObject:@"a.example"]);
}

- (void)testWhoeverLeftEverythingStaysWithoutSubscriptions {
    [self followFive];
    for (LWLibraryPodcast *podcast in self.library.podcasts) [self.library unsubscribe:podcast.identifier];
    [self closeLibrary];
    self.library = [self openLibrary];
    XCTAssertEqualObjects(self.followedHosts, @[]);
}

- (void)testARepairKeepsTheLivePodcasts {
    // Old ones, because the start reads the rows of the new ones.
    NSString *body = [[self.class feed:@"A" head:@"" episodes:3000] stringByReplacingOccurrencesOfString:@"<description>" withString:@"<pubDate>01 Jun 2020 08:00:00 GMT</pubDate><description>"];
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:body]}];
    [self subscribe:@[@"https://a.example/feed"]];
    [self closeLibrary];
    // Only the rows of the episodes, so nothing is noticed before somebody reads them.
    [self damagePages:^BOOL(NSUInteger page, uint8_t kind) { return page > 40 && kind == 0x0D; }];
    self.library = [self openLibrary];
    NSDictionary *registrations = @{@"channel": [NSURL URLWithString:@"https://live.example/feed"]};
    [self.library followRegistrations:registrations];
    [self waitUntil:^BOOL { return [self.library podcastWithID:@"channel"] != nil; }];
    XCTAssertNil(self.library.damagedFile);

    [self episodesOf:self.library.podcasts.firstObject.identifier];
    [self episodesOf:self.library.podcasts.lastObject.identifier];
    [self waitUntil:^BOOL { return self.library.damagedFile != nil; }];
    XCTAssertNotNil([self.library podcastWithID:@"channel"]);
    XCTAssertEqualObjects(self.followedHosts, @[@"a.example"]);
    [self.library followRegistrations:registrations];
    XCTAssertNotNil([self.library podcastWithID:@"channel"]);
}

- (void)testADatabaseOfANewerVersionIsNamedAsSuchAndKeepsTheList {
    [self followFive];
    [self closeLibrary];
    NSURL *list = [self.folder URLByAppendingPathComponent:@"Subscriptions.plist"];
    NSData *before = [NSData dataWithContentsOfURL:list];
    [[LWDatabase databaseWithFile:self.database migrations:[LWEpisodeStore.migrations arrayByAddingObject:@"CREATE TABLE later (x)"] error:nil] close];
    LWWebLoader *loader = [[LWWebLoader alloc] initWithConfiguration:LWTestServer.configuration isLocal:^BOOL(NSString *host) { return NO; }];
    self.library = [[LWPodcastLibrary alloc] initWithFolder:self.folder loader:loader];
    [self waitUntil:^BOOL { return self.library.isNewer; }];
    XCTAssertFalse(self.library.isLoaded);
    XCTAssertNil(self.library.damagedFile);
    XCTAssertEqualObjects([NSData dataWithContentsOfURL:list], before);
}

- (void)testADatabaseThatCouldNotBeOpenedIsTriedAgain {
    [self followFive];
    [self closeLibrary];
    NSFileManager *files = NSFileManager.defaultManager;
    [files setAttributes:@{NSFilePosixPermissions: @0} ofItemAtPath:self.database.path error:nil];
    LWWebLoader *loader = [[LWWebLoader alloc] initWithConfiguration:LWTestServer.configuration isLocal:^BOOL(NSString *host) { return NO; }];
    self.library = [[LWPodcastLibrary alloc] initWithFolder:self.folder loader:loader];
    [self episodesOf:@""];
    XCTAssertFalse(self.library.isLoaded);
    [files setAttributes:@{NSFilePosixPermissions: @0600} ofItemAtPath:self.database.path error:nil];
    [self.library refresh];
    [self waitUntil:^BOOL { return self.followedHosts.count == 5; }];
}

// MARK: - Identity

- (void)testTheIDOfAPodcastThatWasLeftIsStillKnown {
    NSURL *feed = [NSURL URLWithString:@"https://a.example/feed"];
    [self serve:@{feed.absoluteString: [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"<podcast:guid>guid-1</podcast:guid>" episodes:1]]}];
    XCTAssertNil([self.library identifierOfRegistration:@"channel" feed:feed]);
    [self.library followRegistrations:@{@"channel": feed}];
    [self.library refresh];
    [self waitUntil:^BOOL { return [self.library podcastWithID:@"guid-1"] != nil; }];
    [self.library followRegistrations:@{}];
    [self waitUntil:^BOOL { return self.library.podcasts.count == 0; }];
    XCTAssertEqualObjects([self.library identifierOfRegistration:@"channel" feed:nil], @"guid-1");
    XCTAssertEqualObjects([self.library identifierOfRegistration:@"another" feed:[NSURL URLWithString:@"http://a.example/feed/"]], @"guid-1");
}

- (void)testHostsThatAllLeadToOneFeedMakeNoPodcastDisappear {
    NSArray *hosts = [self followFive];
    NSSet *names = [NSSet setWithArray:[self.library.podcasts valueForKey:@"name"]], *IDs = [NSSet setWithArray:[self.library.podcasts valueForKey:@"identifier"]];
    [self letTimePass];
    LWTestServer.handler = ^(NSURLRequest *request) {
        if (![request.URL.host isEqualToString:@"closed.example"]) return [LWTestAnswer answerWithStatus:301 headers:@{@"Location": @"https://closed.example/feed"} body:nil];
        return [LWTestAnswer answerWithStatus:200 headers:nil body:[LWPodcastLibraryTests feed:@"This host has closed" head:@"<podcast:guid>closed</podcast:guid>" episodes:1]];
    };
    [self.library refresh];
    [self waitUntil:^BOOL { return [[NSSet setWithArray:[self.library.podcasts valueForKey:@"name"]] isEqual:[NSSet setWithObject:@"This host has closed"]]; }];
    XCTAssertEqualObjects(self.followedHosts, hosts);

    // The hosts answer by themselves again.
    [self letTimePass];
    LWTestServer.handler = ^(NSURLRequest *request) {
        return [LWTestAnswer answerWithStatus:200 headers:nil body:[LWPodcastLibraryTests feed:request.URL.host head:@"" episodes:2]];
    };
    [self.library refresh];
    [self waitUntil:^BOOL { return [[NSSet setWithArray:[self.library.podcasts valueForKey:@"name"]] isEqual:names]; }];
    XCTAssertEqualObjects(self.followedHosts, hosts);
    for (NSString *identifier in IDs) XCTAssertNotNil([self.library podcastWithID:identifier]);
}

- (void)testAPodcastGoesOnAtItsNewPlaceOnceTheOldOneIsGone {
    LWTestAnswer *there = [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"" episodes:2]];
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:301 headers:@{@"Location": @"https://b.example/feed"} body:nil], @"https://b.example/feed": there}];
    [self subscribe:@[@"https://a.example/feed"]];
    XCTAssertEqualObjects(self.followedHosts, @[@"a.example"]);

    [self letTimePass];
    [self serve:@{@"https://b.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:[self.class feed:@"A" head:@"" episodes:3]]}];
    [self.library refresh];
    [self waitUntil:^BOOL { return [self episodesOf:self.library.podcasts.firstObject.identifier].count == 3; }];
    XCTAssertEqual(self.library.podcasts.firstObject.failures, 0);
}

- (void)testAnUnchangedAnswerCountsOnlyFromThePlaceTheMarksBelongTo {
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:301 headers:@{@"Location": @"https://b.example/feed"} body:nil],
                  @"https://b.example/feed": [LWTestAnswer answerWithStatus:200 headers:@{@"ETag": @"\"1\""} body:[self.class feed:@"B" head:@"" episodes:1]]}];
    [self subscribe:@[@"https://a.example/feed"]];
    [self letTimePass];
    LWTestServer.handler = ^(NSURLRequest *request) {
        if ([request valueForHTTPHeaderField:@"If-None-Match"]) return [LWTestAnswer answerWithStatus:304 headers:nil body:nil];
        return [LWTestAnswer answerWithStatus:200 headers:nil body:[LWPodcastLibraryTests feed:@"A" head:@"" episodes:2]];
    };
    [self.library refresh];
    [self waitUntil:^BOOL { return [self.library.podcasts.firstObject.name isEqualToString:@"A"]; }];
}

- (void)testTheIDChangesOnlyOnce {
    NSString *(^bodyWith)(int) = ^(int i) {
        return [LWPodcastLibraryTests feed:[NSString stringWithFormat:@"Name %d", i] head:[NSString stringWithFormat:@"<podcast:guid>g%d</podcast:guid>", i] episodes:1];
    };
    [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:bodyWith(0)]}];
    [self subscribe:@[@"https://a.example/feed"]];
    for (int i = 1; i < 4; i++) {
        [self letTimePass];
        [self serve:@{@"https://a.example/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:bodyWith(i)]}];
        [self.library refresh];
        NSString *name = [NSString stringWithFormat:@"Name %d", i];
        [self waitUntil:^BOOL { return [self.library.podcasts.firstObject.name isEqualToString:name]; }];
        XCTAssertEqualObjects(self.library.podcasts.firstObject.identifier, @"g0");
    }
}

// MARK: - Chapters

- (NSArray<LWEpisodeChapter *> *)chaptersOf:(LWEpisode *)episode {
    __block NSArray *chapters = nil;
    [self.library loadChaptersOfEpisode:episode.number completion:^(NSArray<LWEpisodeChapter *> *answer) {
        XCTAssertTrue(NSThread.isMainThread);
        chapters = answer;
    }];
    [self waitUntil:^BOOL { return chapters != nil; }];
    return chapters;
}

- (void)testChaptersComeFromTheFeedOrFromTheirFile {
    NSString *(^item)(NSString *, NSString *) = ^(NSString *guid, NSString *more) {
        return [NSString stringWithFormat:@"<item><guid>%@</guid><title>%@</title><enclosure url='https://cdn.example.com/%@.mp3'/>%@</item>", guid, guid, guid, more];
    };
    NSString *feed = [NSString stringWithFormat:@"<rss xmlns:podcast='https://podcastindex.org/namespace/1.0' xmlns:psc='http://podlove.org/simple-chapters'><channel><title>A</title>%@%@%@%@</channel></rss>",
                      item(@"feed", @"<psc:chapters><psc:chapter start='0' title='Aus dem Feed'/></psc:chapters>"),
                      item(@"file", @"<podcast:chapters url='https://a.example.com/chapters.json' type='application/json+chapters'/>"),
                      item(@"gone", @"<podcast:chapters url='https://a.example.com/gone.json' type='application/json+chapters'/>"), item(@"none", @"")];
    [self serve:@{
        @"https://a.example.com/feed": [LWTestAnswer answerWithStatus:200 headers:nil body:feed],
        @"https://a.example.com/chapters.json": [LWTestAnswer answerWithStatus:200 headers:nil body:@"{\"chapters\":[{\"startTime\":3,\"title\":\"Aus der Datei\"}]}"]
    }];
    [self subscribe:@[@"https://a.example.com/feed"]];
    NSMutableDictionary<NSString *, LWEpisode *> *episodes = NSMutableDictionary.new;
    for (LWEpisode *episode in [self episodesOf:self.library.podcasts.firstObject.identifier]) episodes[episode.guid] = episode;

    XCTAssertEqualObjects([[self chaptersOf:episodes[@"feed"]] valueForKey:@"title"], @[@"Aus dem Feed"]);
    XCTAssertEqualObjects([[self chaptersOf:episodes[@"file"]] valueForKey:@"title"], @[@"Aus der Datei"]);
    XCTAssertEqualObjects([self chaptersOf:episodes[@"gone"]], @[]);
    XCTAssertEqualObjects([self chaptersOf:episodes[@"none"]], @[]);

    NSUInteger before = LWTestServer.requests.count;
    XCTAssertEqual([self chaptersOf:episodes[@"file"]].count, 1);
    XCTAssertEqual(LWTestServer.requests.count, before);
}

@end
