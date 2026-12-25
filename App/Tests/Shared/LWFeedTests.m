//
//  LWFeedTests.m
//  Reading good, odd and hostile feeds.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWFeed.h"
#import "LWForeignXML.h"

/// Counts what a parser tells.
@interface LWCountingReader : LWForeignXMLReader
@property (nonatomic) NSUInteger count;
@end
@implementation LWCountingReader
- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)element namespaceURI:(NSString *)space qualifiedName:(NSString *)qualified
    attributes:(NSDictionary<NSString *, NSString *> *)attributes { if ([self hasTimeFor:parser]) self.count++; }
- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string { if ([self hasTimeFor:parser]) self.count++; }
@end

@interface LWFeedTests : XCTestCase
@end

@implementation LWFeedTests

/// A feed with these elements in its channel.
- (NSString *)feed:(NSString *)content {
    return [NSString stringWithFormat:@"<?xml version='1.0' encoding='UTF-8'?><rss version='2.0' xmlns:itunes='http://www.itunes.com/dtds/podcast-1.0.dtd' "
            "xmlns:podcast='https://podcastindex.org/namespace/1.0' xmlns:content='http://purl.org/rss/1.0/modules/content/' "
            "xmlns:psc='http://podlove.org/simple-chapters' xmlns:media='http://search.yahoo.com/mrss/'><channel>%@</channel></rss>", content];
}

- (LWFeed *)read:(NSString *)xml {
    NSError *error = nil;
    LWFeed *feed = [LWFeed feedWithData:[xml dataUsingEncoding:NSUTF8StringEncoding] address:[NSURL URLWithString:@"https://example.com/pod/feed.xml"] error:&error];
    XCTAssertEqual(feed == nil, error != nil);
    return feed;
}

- (void)testEveryFieldOfThePodcastIsRead {
    LWFeed *feed = [self read:[self feed:@"<title>Kaffee &amp; Kuchen</title><link>https://example.com</link><description><![CDATA[<p>Zwei <b>reden</b>.</p>]]></description>"
        "<language>de-AT</language><itunes:author>Ada</itunes:author><image><url>old.png</url><title>Nicht der Titel</title></image><itunes:image href='cover.jpg'/>"
        "<podcast:guid>ABC</podcast:guid><podcast:locked owner='a@example.com'>yes</podcast:locked><itunes:new-feed-url>https://example.org/new</itunes:new-feed-url>"]];
    XCTAssertEqualObjects(feed.title, @"Kaffee & Kuchen");
    XCTAssertEqualObjects(feed.text, @"Zwei reden.");
    XCTAssertEqualObjects(feed.creator, @"Ada");
    XCTAssertEqualObjects(feed.language, @"de-AT");
    XCTAssertEqualObjects(feed.website.absoluteString, @"https://example.com");
    XCTAssertEqualObjects(feed.cover.absoluteString, @"https://example.com/pod/cover.jpg");
    XCTAssertEqualObjects(feed.guid, @"ABC");
    XCTAssertEqualObjects(feed.movedTo.absoluteString, @"https://example.org/new");
    XCTAssertTrue(feed.isLocked);
    XCTAssertTrue(feed.isComplete);
    XCTAssertEqual(feed.episodes.count, 0u);
}

- (void)testTheCoverOfPlainRSSIsReadWhereNoOtherIsNamed {
    LWFeed *feed = [self read:[self feed:@"<title>Pod</title><image><url>old.png</url><title>Nicht der Titel</title></image>"]];
    XCTAssertEqualObjects(feed.cover.absoluteString, @"https://example.com/pod/old.png");
    XCTAssertEqualObjects(feed.title, @"Pod");
}

- (void)testEveryFieldOfAnEpisodeIsRead {
    LWFeed *feed = [self read:[self feed:@"<title>P</title><item><title>Eins</title><guid isPermaLink='false'>e1</guid><pubDate>Tue, 02 Jun 2026 08:30:00 +0200</pubDate>"
        "<itunes:duration>1:02:03</itunes:duration><enclosure url='https://cdn.example.com/1.mp3?x=1' length='1234' type='audio/mpeg'/><link>/1</link><itunes:image href='1.jpg'/>"
        "<description>Kurz</description><content:encoded><![CDATA[<p>Lang und <a href='https://example.org/a'>mehr</a></p>]]></content:encoded><media:title>Falsch</media:title>"
        "<podcast:person role='host'>Ada</podcast:person><podcast:person>Bob</podcast:person><podcast:person>Ada</podcast:person>"
        "<podcast:chapters url='1.json' type='application/json+chapters'/><podcast:transcript url='1.txt' type='text/plain'/><podcast:transcript url='1.vtt' type='text/vtt'/>"
        "<psc:chapters><psc:chapter start='00:01:00.500' title='Zwei' href='https://example.org/z'/><psc:chapter start='0' title='Eins'/></psc:chapters></item>"]];
    LWEpisode *episode = feed.episodes.firstObject;
    XCTAssertEqualObjects(episode.guid, @"e1");
    XCTAssertEqualObjects(episode.title, @"Eins");
    XCTAssertEqual(episode.date.timeIntervalSince1970, 1780381800);
    XCTAssertEqual(episode.duration, 3723);
    XCTAssertEqualObjects(episode.audio.absoluteString, @"https://cdn.example.com/1.mp3?x=1");
    XCTAssertEqual(episode.audioBytes, 1234);
    XCTAssertEqualObjects(episode.website.absoluteString, @"https://example.com/1");
    XCTAssertEqualObjects(episode.cover.absoluteString, @"https://example.com/pod/1.jpg");
    XCTAssertEqualObjects(episode.text, @"Lang und mehr");
    XCTAssertEqualObjects(episode.links.firstObject.title, @"mehr");
    XCTAssertEqualObjects(episode.persons, (@[@"Ada", @"Bob"]));
    XCTAssertEqualObjects([episode.chapters valueForKey:@"title"], (@[@"Eins", @"Zwei"]));
    XCTAssertEqual(episode.chapters.lastObject.start, 60.5);
    XCTAssertEqualObjects(episode.chaptersFile.lastPathComponent, @"1.json");
    XCTAssertEqualObjects(episode.transcript.lastPathComponent, @"1.vtt");
    XCTAssertEqualObjects(episode.transcriptType, @"text/vtt");
}

- (void)testDatesInManyNotationsAreReadAndImpossibleOnesAreLeftOut {
    NSDictionary<NSString *, NSNumber *> *dates = @{
        @"Tue, 02 Jun 2026 08:30:00 GMT": @1780389000, @"2 Jun 2026 08:30 EST": @1780407000, @"Di, 02 Dez 2025 08:30:00 +0100": @1764660600,
        @"2026-06-02T08:30:00Z": @1780389000, @"2026-06-02T08:30:00.123+02:00": @1780381800, @"Tue, 02 Jun 26 08:30:00 -0000": @1780389000, @"2026-06-02": @1780358400,
        @"Thu, 01 Jan 1970 00:00:00 GMT": @0, @"Fri, 01 Jan 2126 00:00:00 GMT": @0, @"gestern": @0, @"32 Foo 2026 99:99:99": @0
    };
    for (NSString *text in dates) {
        NSString *item = [NSString stringWithFormat:@"<item><pubDate>%@</pubDate><enclosure url='https://example.com/1.mp3'/></item>", text];
        XCTAssertEqual([self read:[self feed:item]].episodes.firstObject.date.timeIntervalSince1970, dates[text].doubleValue, @"%@", text);
    }
}

- (void)testAnEpisodeNeedsAudioAndIsKnownByItsFileWithoutAGuid {
    LWFeed *feed = [self read:[self feed:@"<title>P</title><item><title>Artikel</title></item><item><title>Bild</title><enclosure url='https://example.com/a.jpg' type='image/jpeg'/></item>"
        "<item><title>Lokal</title><enclosure url='file:///etc/passwd' type='audio/mpeg'/></item><item><enclosure url='https://example.com/a.mp3?token=1'/></item>"]];
    XCTAssertEqual(feed.episodes.count, 1u);
    XCTAssertEqualObjects(feed.episodes.firstObject.guid, @"example.com/a.mp3");
    XCTAssertEqualObjects(feed.episodes.firstObject.title, @"P");
}

- (void)testRepeatedEpisodesCountOnceAndASharedGuidIsReplacedByTheFile {
    NSString *item = @"<item><title>%@</title><guid>%@</guid><enclosure url='https://example.com/%@.mp3'/></item>";
    NSMutableString *items = NSMutableString.new;
    for (NSArray *e in @[@[@"A", @"1", @"a"], @[@"A", @"1", @"a"], @[@"B", @"same", @"b"], @[@"C", @"same", @"c"]]) [items appendFormat:item, e[0], e[1], e[2]];
    XCTAssertEqualObjects([[self read:[self feed:items]].episodes valueForKey:@"guid"], (@[@"1", @"example.com/b.mp3", @"example.com/c.mp3"]));
}

- (void)testABrokenFeedKeepsWhatWasReadAndSaysThatItIsNotWhole {
    NSString *whole = [self feed:@"<title>P</title><item><guid>1</guid><enclosure url='https://example.com/1.mp3'/></item><item><guid>2</guid>&broken;"];
    LWFeed *feed = [self read:whole];
    XCTAssertEqual(feed.episodes.count, 1u);
    XCTAssertFalse(feed.isComplete);
    for (NSString *text in @[@"", @"<html><body>404</body></html>", @"not xml", @"<rss></rss>", @"{}"]) XCTAssertNil([self read:text], @"%@", text);
}

- (void)testEntitiesAndEndlessDepthAreRefused {
    NSString *bomb = @"<!DOCTYPE rss [<!ENTITY a 'aaaaaaaaaa'><!ENTITY b '&a;&a;&a;&a;&a;&a;&a;&a;'>]><rss><channel><title>&b;</title></channel></rss>";
    XCTAssertNil([self read:bomb]);
    NSURL *secret = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [@"secret" writeToURL:secret atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [self addTeardownBlock:^{ [NSFileManager.defaultManager removeItemAtURL:secret error:nil]; }];
    NSString *curious = [NSString stringWithFormat:@"<!DOCTYPE rss [<!ENTITY a SYSTEM '%@'>]><rss><channel><title>P&a;</title></channel></rss>", secret];
    XCTAssertFalse([[self read:curious].title containsString:@"secret"]);

    NSString *deep = [@"" stringByPaddingToLength:300000 withString:@"<a>" startingAtIndex:0];
    XCTAssertFalse([self read:[self feed:[@"<title>P</title>" stringByAppendingString:deep]]].isComplete);

    NSError *error = nil;
    XCTAssertNil([LWFeed feedWithData:[NSMutableData dataWithLength:LWFeedLargestSize + 1] address:[NSURL URLWithString:@"https://example.com"] error:&error]);
    XCTAssertEqual(error.code, LWFeedErrorTooLarge);
}

/// An element with ever new attributes.
- (NSString *)crowdOf:(int)count {
    NSMutableString *tag = [NSMutableString stringWithString:@"<a"];
    for (int i = 0; i < count; i++) [tag appendFormat:@" a%d=''", i];
    return [tag stringByAppendingString:@"/>"];
}

- (void)testAnElementWithoutMeasureIsRefusedBeforeItCostsTime {
    NSDate *start = NSDate.date;
    NSString *crowd = [self feed:[@"<title>P</title>" stringByAppendingString:[self crowdOf:160000]]];
    XCTAssertNil([self read:crowd]);
    NSString *longOne = [@"" stringByPaddingToLength:200000 withString:@"x" startingAtIndex:0];
    XCTAssertNil(([self read:[self feed:[NSString stringWithFormat:@"<title>P</title><a b='%@'/>", longOne]]]));
    // Nothing hides it: neither a quoted `>` nor what only looks like a comment, nor another notation of the letters.
    XCTAssertNil(([self read:[self feed:[NSString stringWithFormat:@"<b c='>' d=\"'<!--\"/>%@", [self crowdOf:160000]]]]));
    NSString *types = [NSString stringWithFormat:@"<!DOCTYPE rss [<!-- > <![CDATA[ -->]><rss><channel><title>P</title>%@</channel></rss>", [self crowdOf:160000]];
    XCTAssertNil([self read:types]);
    NSURL *address = [NSURL URLWithString:@"https://example.com/feed"];
    XCTAssertNil([LWFeed feedWithData:[crowd dataUsingEncoding:NSUTF16StringEncoding] address:address error:NULL]);
    NSString *hidden = [[crowd stringByReplacingOccurrencesOfString:@"UTF-8" withString:@"UTF-7"] stringByReplacingOccurrencesOfString:@"<a" withString:@"+ADw-a"];
    XCTAssertNil([LWFeed feedWithData:[hidden dataUsingEncoding:NSUTF8StringEncoding] address:address error:NULL]);
    XCTAssertLessThan(-start.timeIntervalSinceNow, 2);
}

- (void)testWhatLooksLikeALongTagInsideOfATextDoesNoHarm {
    NSString *crowd = [self crowdOf:20000];
    LWFeed *feed = [self read:[self feed:[NSString stringWithFormat:@"<!-- <a ' %@ --><title>P</title><description><![CDATA[<p '>%@]]></description>", crowd, crowd]]];
    XCTAssertEqualObjects(feed.title, @"P");
    XCTAssertTrue(feed.isComplete);
}

- (void)testOtherEncodingsAreRead {
    NSURL *address = [NSURL URLWithString:@"https://example.com/feed"];
    NSString *xml = @"<?xml version=\"1.0\" encoding=\"%@\"?><rss><channel><title>K\u00E4se</title></channel></rss>";
    NSDictionary<NSString *, NSNumber *> *encodings = @{@"ISO-8859-1": @(NSISOLatin1StringEncoding), @"windows-1252": @(NSWindowsCP1252StringEncoding),
                                                        @"utf-8": @(NSUTF8StringEncoding), @"UTF-16": @(NSUTF16StringEncoding)};
    for (NSString *name in encodings) {
        NSData *data = [[NSString stringWithFormat:xml, name] dataUsingEncoding:encodings[name].unsignedIntegerValue];
        XCTAssertEqualObjects([LWFeed feedWithData:data address:address error:NULL].title, @"K\u00E4se", @"%@", name);
    }
}

- (void)testReadingEndsAfterItsShareOfProcessorTime {
    NSString *many = [@"" stringByPaddingToLength:4000000 withString:@"<b/>" startingAtIndex:0], *text = [@"" stringByPaddingToLength:4000000 withString:@"&amp;" startingAtIndex:0];
    for (NSString *body in @[many, text]) {
        NSData *data = [[NSString stringWithFormat:@"<a>%@</a>", body] dataUsingEncoding:NSUTF8StringEncoding];
        LWCountingReader *reader = LWCountingReader.new;
        XCTAssertFalse([reader read:data within:0.02]);
        XCTAssertTrue(reader.isHostile);
        XCTAssertLessThan(reader.count, 700000U);
        reader = LWCountingReader.new;
        XCTAssertTrue([reader read:data within:60]);
        XCTAssertGreaterThanOrEqual(reader.count, 800000U);
    }
}

- (void)testAVeryLongTextIsShortenedAndTheNumberOfEpisodesIsLimited {
    NSString *text = [@"" stringByPaddingToLength:2000000 withString:@"Wort " startingAtIndex:0];
    LWFeed *feed = [self read:[self feed:[NSString stringWithFormat:@"<title>%@</title><description>%@</description>", text, text]]];
    XCTAssertLessThanOrEqual(feed.title.length, 500u);
    XCTAssertLessThanOrEqual(feed.text.length, 100000u);

    NSMutableString *items = NSMutableString.new;
    for (int i = 0; i < 10001; i++) [items appendFormat:@"<item><guid>%d</guid><enclosure url='https://example.com/%d.mp3'/></item>", i, i];
    feed = [self read:[self feed:items]];
    XCTAssertEqual(feed.episodes.count, 10000u);
    XCTAssertFalse(feed.isComplete);
}

@end
