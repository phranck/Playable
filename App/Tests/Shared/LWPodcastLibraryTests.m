//
//  LWPodcastLibraryTests.m
//  Feeds are read, told and found again without anybody waiting for them.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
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

- (void)waitUntil:(BOOL (^)(void))condition {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:10];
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

- (void)testAPodcastUnderTwoAddressesIsFollowedOnce {
    NSString *body = [self.class feed:@"A" head:@"<podcast:guid>917393e3-1b1e-5cef-ace4-edaa54e1f810</podcast:guid>" episodes:2];
    LWTestAnswer *answer = [LWTestAnswer answerWithStatus:200 headers:nil body:body];
    [self serve:@{@"https://a.example/mp3": answer, @"https://a.example/m4a": answer}];
    XCTAssertEqual([self subscribe:@[@"https://a.example/mp3"]].added, 1u);
    LWSubscribeResult *result = [self subscribe:@[@"https://a.example/m4a"]];
    XCTAssertEqual(result.added, 0u);
    XCTAssertEqual(result.known, 1u);
    XCTAssertEqual(self.library.podcasts.count, 1u);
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
    XCTAssertEqualObjects(self.library.podcasts.firstObject.feed.host, @"b.example");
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

@end
