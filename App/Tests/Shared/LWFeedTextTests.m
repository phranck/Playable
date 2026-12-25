//
//  LWFeedTextTests.m
//  Addresses, IDs and descriptions that somebody else has written.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <netdb.h>
#import "LWPlainText.h"
#import "LWPodcastID.h"
#import "LWWebAddress.h"

@interface LWFeedTextTests : XCTestCase
@end

@implementation LWFeedTextTests

- (void)testOnlyWebAddressesAreAccepted {
    NSURL *base = [NSURL URLWithString:@"https://example.com/feed/rss.xml"];
    XCTAssertEqualObjects(LWWebAddress(@" https://example.com/a \n", nil).absoluteString, @"https://example.com/a");
    XCTAssertEqualObjects(LWWebAddress(@"../a.mp3", base).absoluteString, @"https://example.com/a.mp3");
    XCTAssertNotNil(LWWebAddress(@"https://exämple.com/größe.mp3", nil));
    for (NSString *text in @[@"", @"a.mp3", @"file:///etc/passwd", @"javascript:alert(1)", @"ftp://example.com/a", @"https://", @"feed://example.com", @"data:text/html,x"]) {
        XCTAssertNil(LWWebAddress(text, nil), @"%@", text);
    }
    XCTAssertNil(LWWebAddress(nil, nil));
}

- (void)testLocalHostsAreRecognizedInEveryNotation {
    for (NSString *host in @[@"localhost", @"LOCALHOST.", @"127.0.0.1", @"127.1", @"2130706433", @"0x7f000001", @"0177.0.0.1", @"10.0.0.8", @"192.168.1.1", @"172.16.0.1",
                             @"169.254.169.254", @"100.64.0.1", @"0.0.0.0", @"224.0.0.1", @"::1", @"[::1]", @"fe80::1%en0", @"fd00::1", @"::ffff:10.0.0.1",
                             @"64:ff9b::7f00:1", @"2002:7f00:1::", @"macserver", @"macserver.local", @"router.lan", @"a.localhost", @"", @"x.home.arpa"]) {
        XCTAssertTrue(LWIsLocalHost(host), @"%@", host);
    }
    XCTAssertTrue(LWIsLocalHost(nil));
    for (NSString *host in @[@"example.com", @"8.8.8.8", @"172.32.0.1", @"100.128.0.1", @"198.18.0.4", @"2606:4700::1111", @"local.example.com", @"::ffff:8.8.8.8"]) {
        XCTAssertFalse(LWIsLocalHost(host), @"%@", host);
    }
}

- (void)testResolvedAddressesAreJudgedLikeWrittenOnes {
    for (NSString *number in @[@"127.0.0.1", @"192.168.3.4", @"fe80::1", @"8.8.8.8", @"2606:4700::1111"]) {
        struct addrinfo hints = {.ai_flags = AI_NUMERICHOST, .ai_socktype = SOCK_STREAM}, *found = NULL;
        XCTAssertEqual(getaddrinfo(number.UTF8String, NULL, &hints, &found), 0);
        XCTAssertEqual(LWIsLocalAddress(found->ai_addr), LWIsLocalHost(number), @"%@", number);
        freeaddrinfo(found);
    }
}

- (void)testThePermanentIDFollowsTheOpenRule {
    // The example of the Podcasting 2.0 specification.
    NSString *expected = @"9b024349-ccf0-5f69-a609-6b82873eab3c";
    for (NSString *feed in @[@"https://podnews.net/rss", @"http://podnews.net/rss/", @" podnews.net/rss// "]) XCTAssertEqualObjects(LWPodcastID(nil, feed), expected, @"%@", feed);
    XCTAssertEqualObjects(LWPodcastID(@"  ", @"https://podnews.net/rss"), expected);
    XCTAssertEqualObjects(LWPodcastID(@" 917393E3-1B1E-5CEF-ACE4-EDAA54E1F810 ", @"https://podnews.net/rss"), @"917393e3-1b1e-5cef-ace4-edaa54e1f810");
    XCTAssertNil(LWPodcastID(nil, nil));
    XCTAssertNil(LWPodcastID(@"", @"https://"));
}

- (void)testADescriptionBecomesPlainTextWithItsLinks {
    NSArray<LWEpisodeLink *> *links = nil;
    NSString *html = @"<p>Hallo &amp; <b>willkommen</b>&#33;</p>\n<script>alert('x')</script><ul><li>Eins</li><li><a class=x href=\"https://example.com/?a=1&amp;b=2\">Zwei</a></li></ul>"
                      "<p>Ende<br/>wirklich <a href='javascript:x'>nie</a> <!-- <p>nicht</p> --><a href='https://example.org'></a></p>";
    XCTAssertEqualObjects(LWPlainText(html, 1000, &links), @"Hallo & willkommen!\n\n• Eins\n• Zwei\n\nEnde\nwirklich nie");
    XCTAssertEqualObjects([links valueForKey:@"title"], (@[@"Zwei", @"https://example.org"]));
    XCTAssertEqualObjects(links.firstObject.address.absoluteString, @"https://example.com/?a=1&b=2");
}

- (void)testTextWithoutHTMLKeepsItsLinesAndItsSigns {
    XCTAssertEqualObjects(LWPlainText(@"Eins\r\nZwei\n\n\n\n3 < 4 & 5 > 2 &unknown;", 1000, NULL), @"Eins\nZwei\n\n3 < 4 & 5 > 2 &unknown;");
    XCTAssertEqualObjects(LWPlainText(nil, 1000, NULL), @"");
    XCTAssertEqualObjects(LWPlainName(@"  Folge\n 12:\u202E <i>Größe</i> 🎧 "), @"Folge 12: Größe 🎧");
}

- (void)testBrokenAndHostileHTMLEndsAndStaysShort {
    XCTAssertEqualObjects(LWPlainText(@"Text <a href=\"https://example.com", 1000, NULL), @"Text");
    XCTAssertEqualObjects(LWPlainText(@"🎧🎧🎧", 3, NULL), @"🎧");
    NSString *many = [@"" stringByPaddingToLength:2000000 withString:@"<p><a href=x>&#x1F3A7;" startingAtIndex:0];
    NSDate *start = NSDate.date;
    XCTAssertLessThanOrEqual(LWPlainText(many, 100000, NULL).length, 100001u);
    XCTAssertLessThan(-start.timeIntervalSinceNow, 2.0);
    many = [@"" stringByPaddingToLength:1000000 withString:@"<" startingAtIndex:0];
    XCTAssertEqual(LWPlainText(many, 100, NULL).length, 100u);
    many = [@"" stringByPaddingToLength:300000 withString:@"<style" startingAtIndex:0];
    XCTAssertEqualObjects(LWPlainText(many, 100, NULL), @"");
}

@end
