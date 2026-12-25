//
//  LWOPMLTests.m
//  Files of other podcast apps, as they are and as they should not be.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWFeed.h"
#import "LWOPML.h"

@interface LWOPMLTests : XCTestCase
@end

@implementation LWOPMLTests

- (NSArray<LWOPMLEntry *> *)read:(NSString *)body {
    NSString *file = [NSString stringWithFormat:@"<?xml version='1.0'?><opml version='1.0'><head><title>Abos</title></head><body>%@</body></opml>", body];
    return LWOPMLEntries([file dataUsingEncoding:NSUTF8StringEncoding], NULL);
}

- (NSInteger)problemOf:(NSString *)file {
    NSError *error = nil;
    XCTAssertNil(LWOPMLEntries([file dataUsingEncoding:NSUTF8StringEncoding], &error));
    XCTAssertEqualObjects(error.domain, LWFeedErrorDomain);
    return error.code;
}

- (void)testPodcastsInFoldersAreFoundOnce {
    NSArray<LWOPMLEntry *> *entries = [self read:@"<outline text='Technik'><outline type='rss' text='Eins &lt;b&gt;fett&lt;/b&gt;' xmlUrl='https://a.example/feed' htmlUrl='https://a.example'/>"
                                       "<outline title='Zwei' xmlURL='http://b.example/feed'/></outline><outline text='Eins' xmlUrl='https://a.example/feed'/>"
                                       "<outline xmlUrl='https://c.example/x'/><outline text='Datei' xmlUrl='file:///etc/passwd'/><outline type='link' text='Nur live' url='https://d.example'/>"];
    XCTAssertEqualObjects([entries valueForKey:@"name"], (@[@"Eins fett", @"Zwei", @"c.example", @"Datei", @"Nur live"]));
    XCTAssertEqualObjects(entries[0].feed.absoluteString, @"https://a.example/feed");
    XCTAssertEqualObjects(entries[0].website.absoluteString, @"https://a.example");
    XCTAssertNil(entries[3].feed, @"Only addresses of the web");
    XCTAssertNil(entries[4].feed);
    XCTAssertEqualObjects(entries[4].website.absoluteString, @"https://d.example");
}

- (void)testAnAddressWithABareAmpersandIsMended {
    NSArray<LWOPMLEntry *> *entries = [self read:@"<outline text='Kunst & K&amp;K' xmlUrl='https://a.example/?a=1&b=2&amp;c=3'/>"];
    XCTAssertEqualObjects(entries.firstObject.feed.absoluteString, @"https://a.example/?a=1&b=2&c=3");
    XCTAssertEqualObjects(entries.firstObject.name, @"Kunst & K&K");
}

- (void)testWhatIsNoListOfPodcastsIsRefused {
    XCTAssertEqual([self problemOf:@""], LWFeedErrorNoPodcast);
    XCTAssertEqual([self problemOf:@"%PDF-1.4"], LWFeedErrorNoPodcast);
    XCTAssertEqual([self problemOf:@"<opml><body/></opml>"], LWFeedErrorNoPodcast);
    XCTAssertEqual([self problemOf:@"<html><outline text='x' xmlUrl='https://a.example'/></html>"], LWFeedErrorNoPodcast);
    XCTAssertEqual([self problemOf:@"<opml><body><outline text='x' xmlUrl='https://a.example'/>"], LWFeedErrorNoPodcast, @"It breaks off");
    XCTAssertEqual([self problemOf:@"<!DOCTYPE opml [<!ENTITY a 'aaaa'>]><opml><body><outline text='&a;' xmlUrl='https://a.example'/></body></opml>"], LWFeedErrorNoPodcast);
    NSString *deep = [@"" stringByPaddingToLength:100 * 9 withString:@"<outline>" startingAtIndex:0];
    XCTAssertEqual([self problemOf:[@"<opml>" stringByAppendingString:deep]], LWFeedErrorNoPodcast);
}

- (void)testAFileHasALimitedSize {
    NSMutableString *body = [NSMutableString stringWithString:@"<opml><body>"];
    for (NSUInteger i = 0; i <= LWOPMLMostEntries; i++) [body appendFormat:@"<outline xmlUrl='https://a.example/%lu'/>", (unsigned long)i];
    [body appendString:@"</body></opml>"];
    XCTAssertEqual([self problemOf:body], LWFeedErrorTooLarge);
    NSError *error = nil;
    XCTAssertNil(LWOPMLEntries([NSMutableData dataWithLength:LWOPMLLargestSize + 1], &error));
    XCTAssertEqual(error.code, LWFeedErrorTooLarge);
}

- (void)testWhatIsWrittenIsReadAgain {
    NSArray<LWOPMLEntry *> *entries = @[
        [[LWOPMLEntry alloc] initWithName:@"\"Käse\" & <Wein>\x01" feed:[NSURL URLWithString:@"https://a.example/?a=1&b=2"] website:[NSURL URLWithString:@"https://a.example"]],
        [[LWOPMLEntry alloc] initWithName:@"Nur live" feed:nil website:[NSURL URLWithString:@"https://d.example"]],
        [[LWOPMLEntry alloc] initWithName:@"Ohne alles" feed:nil website:nil]
    ];
    NSArray<LWOPMLEntry *> *read = LWOPMLEntries(LWOPMLData(entries, @"Playable"), NULL);
    XCTAssertEqual(read.count, 3U);
    XCTAssertEqualObjects(read[0].feed, entries[0].feed);
    XCTAssertEqualObjects(read[0].website, entries[0].website);
    XCTAssertEqualObjects(read[0].name, @"\"Käse\" &", @"What looks like markup is left out as everywhere");
    XCTAssertEqualObjects(read[1].website, entries[1].website);
    XCTAssertEqualObjects(read[2].name, @"Ohne alles");
}

@end
