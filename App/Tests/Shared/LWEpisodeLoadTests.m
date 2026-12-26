//
//  LWEpisodeLoadTests.m
//  How long large feeds and large libraries take, and whether the interface stays free meanwhile.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>
#import "LWEpisodeStore.h"
#import "LWPodcastLibrary.h"
#import "LWTestServer.h"
#import "LWWebLoader.h"

/// The longest the main thread may be held up, in seconds.
static const NSTimeInterval kLongestHold = 0.05;

/// Runs only with SHELF_MEASURES, because it takes its time and needs a quiet Mac.
@interface LWEpisodeLoadTests : XCTestCase
@property (nonatomic) NSURL *folder;
@property (nonatomic) LWPodcastLibrary *library;
@end

@implementation LWEpisodeLoadTests

- (BOOL)setUpWithError:(NSError **)error {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_MEASURES"]);
    self.folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    return YES;
}

- (void)tearDown {
    [self.library close];
    self.library = nil;
    LWTestServer.handler = nil;
    if (self.folder) [NSFileManager.defaultManager removeItemAtURL:self.folder error:nil];
}

- (void)note:(NSString *)line {
    NSURL *file = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:@"episodes-load.txt"];
    NSString *known = [NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:nil] ?: @"";
    [[known stringByAppendingFormat:@"%@\n", line] writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static double usedMegabytes(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &count);
    return info.phys_footprint / 1e6;
}

- (LWPodcastLibrary *)openLibrary {
    LWWebLoader *loader = [[LWWebLoader alloc] initWithConfiguration:LWTestServer.configuration isLocal:^BOOL(NSString *host) { return NO; }];
    return [[LWPodcastLibrary alloc] initWithFolder:self.folder loader:loader];
}

/// Show notes of some 3 KB for each episode, as many podcasts have them. Every tenth one mentions a rare word.
+ (LWTestAnswer *)feed:(NSString *)name episodes:(NSUInteger)count {
    NSArray<NSString *> *words = [@"Wir reden heute über Bücher Musik Technik Politik Garten Reisen Kochen Filme Sterne Wetter Bahn Energie Schule Sprache Geschichte" componentsSeparatedByString:@" "];
    NSMutableString *xml = [NSMutableString stringWithFormat:@"<rss xmlns:itunes='http://www.itunes.com/dtds/podcast-1.0.dtd'><channel><title>%@</title>", name];
    for (NSUInteger i = 0; i < count; i++) {
        NSMutableString *text = NSMutableString.new;
        for (NSUInteger word = 0; word < 400; word++) [text appendFormat:@"%@ ", words[(word * 7 + i * 13 + word * i) % words.count]];
        [xml appendFormat:@"<item><guid>%@-%lu</guid><title>Folge %lu %@</title><pubDate>Mon, 0%lu Jan 20%02lu 10:00:00 GMT</pubDate><itunes:duration>1:02:03</itunes:duration>"
                           "<enclosure url='https://cdn.example.com/%@/%lu.mp3' length='1'/><description><![CDATA[<p>%@</p><p>%@</p>]]></description></item>",
                          name, (unsigned long)i, (unsigned long)i, words[i % words.count], (unsigned long)(i % 9 + 1), (unsigned long)(i % 25 + 1), name, (unsigned long)i,
                          text, i % 10 ? @"" : @"Quastenflosser"];
    }
    return [LWTestAnswer answerWithStatus:200 headers:nil body:[xml stringByAppendingString:@"</channel></rss>"]];
}

/// Waits and watches the main thread.
/// @param longest Receives the longest time it was held up.
/// @return How long it took.
- (NSTimeInterval)timeUntil:(BOOL (^)(void))condition longest:(NSTimeInterval *)longest {
    __block CFTimeInterval last = CACurrentMediaTime(), hold = 0;
    CFTimeInterval start = last;
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.002 repeats:YES block:^(NSTimer *timer) {
        CFTimeInterval now = CACurrentMediaTime();
        hold = MAX(hold, now - last);
        last = now;
    }];
    while (!condition() && last - start < 600) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.002]];
    [timer invalidate];
    XCTAssertTrue(condition());
    if (longest) *longest = hold;
    return CACurrentMediaTime() - start;
}

- (void)testAFeedWithAThousandEpisodesLeavesTheInterfaceFree {
    LWTestAnswer *answer = [self.class feed:@"gross" episodes:1000];
    LWTestServer.handler = ^(NSURLRequest *request) { return answer; };
    self.library = [self openLibrary];
    NSTimeInterval hold = 0;
    [self timeUntil:^BOOL { return self.library.isLoaded; } longest:NULL];
    double before = usedMegabytes();
    __block LWSubscribeResult *result = nil;
    [self.library subscribeToFeeds:@[[[LWFeedReference alloc] initWithAddress:[NSURL URLWithString:@"https://example.com/gross"] name:nil]] progress:nil
                        completion:^(LWSubscribeResult *answer) { result = answer; }];
    NSTimeInterval time = [self timeUntil:^BOOL { return result != nil; } longest:&hold];
    XCTAssertEqual(result.added, 1U);
    XCTAssertLessThan(hold, kLongestHold);
    [self note:[NSString stringWithFormat:@"feed of %.1f MB with 1000 episodes: read and stored in %.0f ms, longest hold %.1f ms, memory +%.0f MB",
                answer.body.length / 1e6, time * 1000, hold * 1000, usedMegabytes() - before]];

    __block NSArray *episodes = nil;
    [self.library loadEpisodesOfPodcast:self.library.podcasts.firstObject.identifier completion:^(NSArray<LWEpisode *> *list) { episodes = list; }];
    time = [self timeUntil:^BOOL { return episodes != nil; } longest:&hold];
    XCTAssertEqual(episodes.count, 1000U);
    XCTAssertLessThan(hold, kLongestHold);
    [self note:[NSString stringWithFormat:@"list of 1000 episodes: %.0f ms, longest hold %.1f ms", time * 1000, hold * 1000]];
}

- (void)testThreeHundredSubscriptionsComeInAndAreThereAtTheNextStart {
    NSMutableArray<LWTestAnswer *> *answers = NSMutableArray.new;
    NSMutableArray<LWFeedReference *> *feeds = NSMutableArray.new;
    for (NSUInteger i = 0; i < 300; i++) {
        [answers addObject:[self.class feed:[NSString stringWithFormat:@"podcast%lu", (unsigned long)i] episodes:50]];
        [feeds addObject:[[LWFeedReference alloc] initWithAddress:[NSURL URLWithString:[NSString stringWithFormat:@"https://example.com/%lu", (unsigned long)i]] name:nil]];
    }
    LWTestServer.handler = ^(NSURLRequest *request) { return answers[request.URL.lastPathComponent.integerValue]; };
    self.library = [self openLibrary];
    [self timeUntil:^BOOL { return self.library.isLoaded; } longest:NULL];
    double before = usedMegabytes();
    __block LWSubscribeResult *result = nil;
    [self.library subscribeToFeeds:feeds progress:nil completion:^(LWSubscribeResult *answer) { result = answer; }];
    NSTimeInterval hold = 0, time = [self timeUntil:^BOOL { return result != nil; } longest:&hold];
    XCTAssertEqual(result.added, 300U);
    XCTAssertLessThan(hold, kLongestHold);
    [self note:[NSString stringWithFormat:@"300 subscriptions with 50 episodes each: %.1f s, longest hold %.1f ms, memory +%.0f MB", time, hold * 1000, usedMegabytes() - before]];

    [self.library close];
    __block BOOL isClosed = NO;
    [self.library loadEpisode:0 completion:^(LWEpisode *episode) { isClosed = YES; }];
    [self timeUntil:^BOOL { return isClosed; } longest:NULL];
    before = usedMegabytes();
    CFTimeInterval start = CACurrentMediaTime();
    self.library = [self openLibrary];
    NSTimeInterval call = CACurrentMediaTime() - start;
    time = [self timeUntil:^BOOL { return self.library.podcasts.count == 300; } longest:&hold];
    XCTAssertLessThan(call, kLongestHold);
    XCTAssertLessThan(hold, kLongestHold);
    [self note:[NSString stringWithFormat:@"start with 300 subscriptions: call %.1f ms, podcasts there after %.0f ms, longest hold %.1f ms, memory +%.1f MB",
                call * 1000, time * 1000, hold * 1000, usedMegabytes() - before]];
}

/// An element with ever new attributes.
+ (NSString *)elementWith:(NSUInteger)count attributes:(NSString *)format {
    NSMutableString *tag = [NSMutableString stringWithString:@"<y"];
    for (NSUInteger i = 0; i < count; i++) [tag appendFormat:format, (unsigned long)i];
    return [tag stringByAppendingString:@"/>"];
}

- (void)testAHostileFeedTakesNoMoreThanItsShare {
    NSMutableString *spaces = NSMutableString.new;
    for (NSUInteger depth = 0; depth < 50; depth++) {
        NSString *tag = [self.class elementWith:90 attributes:[NSString stringWithFormat:@" xmlns:n%lu_%%1$lu='u%%1$lu'", (unsigned long)depth]];
        [spaces appendString:[tag stringByReplacingOccurrencesOfString:@"/>" withString:@">"]];
    }
    NSString *(^fill)(NSString *) = ^(NSString *part) { return [@"" stringByPaddingToLength:LWFeedLargestSize / 2 / part.length * part.length withString:part startingAtIndex:0]; };
    NSDictionary<NSString *, NSString *> *bodies = @{
        @"160000 attributes": [self.class elementWith:160000 attributes:@" a%lu=''"],
        @"320000 attributes": [self.class elementWith:320000 attributes:@" a%lu=''"],
        @"many elements with 100 attributes": fill([self.class elementWith:100 attributes:@" a%lu=''"]),
        @"many elements with 90 names from far away": [spaces stringByAppendingString:fill([self.class elementWith:90 attributes:@" n0_%1$lu:a%1$lu=''"])],
        @"many episodes full of entities": fill([NSString stringWithFormat:@"<item><enclosure url='https://a.example/1'/><description>%@</description></item>",
                                                 [@"" stringByPaddingToLength:500000 withString:@"&lt;a&gt;" startingAtIndex:0]]),
    };
    for (NSString *name in bodies) {
        NSData *data = [[NSString stringWithFormat:@"<rss><channel><title>P</title>%@</channel></rss>", bodies[name]] dataUsingEncoding:NSUTF8StringEncoding];
        CFTimeInterval start = CACurrentMediaTime();
        LWFeed *feed = [LWFeed feedWithData:data address:[NSURL URLWithString:@"https://example.com/feed"] error:NULL];
        NSTimeInterval time = CACurrentMediaTime() - start;
        [self note:[NSString stringWithFormat:@"hostile feed of %.1f MB, %@: %@ after %.3f s", data.length / 1e6, name, feed ? @"read" : @"refused", time]];
        XCTAssertLessThan(time, 8);
    }
}

- (void)testSearchInAHundredThousandEpisodes {
    LWEpisodeStore *store = [[LWEpisodeStore alloc] initWithFolder:self.folder];
    CFTimeInterval start = CACurrentMediaTime();
    for (NSUInteger i = 0; i < 100; i++) {
        @autoreleasepool {
            NSURL *address = [NSURL URLWithString:[NSString stringWithFormat:@"https://example.com/%lu", (unsigned long)i]];
            LWFeed *feed = [LWFeed feedWithData:[self.class feed:[NSString stringWithFormat:@"podcast%lu", (unsigned long)i] episodes:1000].body address:address error:NULL];
            NSString *identifier = [store subscribeToFeed:address name:nil added:NULL];
            XCTAssertNotNil([store keepFeed:feed ofPodcast:identifier state:[store stateOfFeed:identifier] nextAt:NSDate.distantFuture]);
        }
    }
    unsigned long long size = 0;
    for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:self.folder includingPropertiesForKeys:nil options:0 error:nil]) {
        size += [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil].fileSize;
    }
    [self note:[NSString stringWithFormat:@"100000 episodes: read and stored in %.0f s, %.0f MB on disk", CACurrentMediaTime() - start, size / 1e6]];

    for (NSString *text in @[@"Quastenflosser", @"quast", @"Musik", @"mu", @"m", @"Folge 77 Musik", @"gibtesnicht"]) {
        start = CACurrentMediaTime();
        NSUInteger count = [store episodesMatching:text limit:100].count;
        NSTimeInterval time = CACurrentMediaTime() - start;
        [self note:[NSString stringWithFormat:@"search for \"%@\": %lu episodes in %.0f ms", text, (unsigned long)count, time * 1000]];
        XCTAssertLessThan(time, 1);
    }
    start = CACurrentMediaTime();
    XCTAssertEqual([store episodesSince:NSDate.distantPast limit:100].count, 100U);
    [self note:[NSString stringWithFormat:@"latest 100 of 100000 episodes: %.0f ms", (CACurrentMediaTime() - start) * 1000]];
    [store close];
}

@end
