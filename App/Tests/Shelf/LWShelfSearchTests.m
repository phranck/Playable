//
//  LWShelfSearchTests.m
//  What a few typed letters find.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfSearch.h"
#import "Macros.h"
#import "XCTestCase+Playable.h"

@interface LWShelfSearchTests : XCTestCase
@end

@implementation LWShelfSearchTests

static LWShelfPodcast *By(NSString *creator, NSString *name) {
    let podcast = [[LWShelfPodcast alloc] initWithIdentifier:name name:name];
    podcast.creator = creator;
    return podcast;
}

/// The names of what a text finds among a few podcasts.
static NSArray<NSString *> *Found(NSString *text) {
    let search = [[LWShelfSearch alloc] initWithPodcasts:@[
        By(@"Tim Pritlove", @"Freak Show"), By(@"Holger Klein", @"Wrint"), By(@"Die Domführer", @"Köln entdecken"), By(@"Wrint Fans", @"Abendrunde"),
        By(@"Toby Baier", @"Einschlafen Podcast"), By(@"", @"Straßenbahn"), By(@"", @"Der Schlaf"), By(@"Chaos Computer Club", @"Chaosradio")]];
    return [[search podcastsMatching:text] valueForKey:@"name"];
}

- (void)testNothingTypedFindsNothing {
    XCTAssertEqualObjects(Found(@""), @[]);
    XCTAssertEqualObjects(Found(@"  -"), @[]);
}

- (void)testNamesComeBeforeCreators {
    XCTAssertEqualObjects(Found(@"wrint"), (@[@"Wrint", @"Abendrunde"]));
    XCTAssertEqualObjects(Found(@"pritl"), (@[@"Freak Show"]));
}

- (void)testTheBeginningOfAWordComesBeforeItsMiddle {
    XCTAssertEqualObjects(Found(@"schlaf"), (@[@"Der Schlaf", @"Einschlafen Podcast"]));
}

- (void)testUmlautsCanBeWrittenInEveryWay {
    for (NSString *text in @[@"Köln", @"Koeln", @"koln", @"KÖLN"]) XCTAssertEqualObjects(Found(text), (@[@"Köln entdecken"]), @"%@", text);
    XCTAssertEqualObjects(Found(@"strassen"), (@[@"Straßenbahn"]));
}

- (void)testEveryWordHasToFitInAnyOrder {
    XCTAssertEqualObjects(Found(@"show freak"), (@[@"Freak Show"]));
    XCTAssertEqualObjects(Found(@"tim freak"), (@[@"Freak Show"]));
    XCTAssertEqualObjects(Found(@"freak wrint"), @[]);
}

- (void)testSpacesDoNotMatter {
    XCTAssertEqualObjects(Found(@"freakshow"), (@[@"Freak Show"]));
    XCTAssertEqualObjects(Found(@"chaos radio"), (@[@"Chaosradio"]));
}

- (void)testSmallTyposAreForgiven {
    for (NSString *text in @[@"Choasradio", @"Chaosrdio", @"Chaoosradio", @"Chaosradip", @"choas"]) XCTAssertEqualObjects(Found(text), (@[@"Chaosradio"]), @"%@", text);
    XCTAssertEqualObjects(Found(@"xyz"), @[]);
    XCTAssertEqualObjects(Found(@"Fahrrad"), @[]);
}

- (void)testAndCanBeWrittenInEveryWay {
    let search = [[LWShelfSearch alloc] initWithPodcasts:@[By(@"", @"Fest & Flauschig"), By(@"", @"Kaffee und Kuchen"), By(@"", @"Rock and Roll"), By(@"", @"Undine")]];
    NSArray<NSString *> *(^found)(NSString *) = ^(NSString *text) { return [[search podcastsMatching:text] valueForKey:@"name"]; };
    for (NSString *text in @[@"fest & flauschig", @"fest und flauschig", @"fest and flauschig", @"fest&flauschig", @"fest un", @"fest an"]) {
        XCTAssertEqualObjects(found(text), (@[@"Fest & Flauschig"]), @"%@", text);
    }
    for (NSString *text in @[@"kaffee & kuchen", @"kaffee and kuchen"]) XCTAssertEqualObjects(found(text), (@[@"Kaffee und Kuchen"]), @"%@", text);
    for (NSString *text in @[@"rock & roll", @"rock und roll"]) XCTAssertEqualObjects(found(text), (@[@"Rock and Roll"]), @"%@", text);
    XCTAssertEqualObjects(found(@"undi"), (@[@"Undine"]));
}

- (void)testOnlyTheBeginningOfALongTextCounts {
    let pasted = [@"freak " stringByPaddingToLength:LWShelfSearchLimit + 50 withString:@"show " startingAtIndex:0];
    XCTAssertEqual([LWShelfSearch searchableText:pasted].length, LWShelfSearchLimit);
    XCTAssertEqualObjects([LWShelfSearch searchableText:@"freak"], @"freak");
    XCTAssertEqualObjects(Found([pasted stringByAppendingString:@"wrint"]), (@[@"Freak Show"]));
    // Nothing is cut in the middle of a character.
    let flags = [@"" stringByPaddingToLength:LWShelfSearchLimit - 1 withString:@"a" startingAtIndex:0];
    XCTAssertEqualObjects([LWShelfSearch searchableText:[flags stringByAppendingString:@"🇩🇪"]], flags);
}

- (void)testEqualHitsStartWithTheMostFollowed {
    let small = By(@"", @"Technik A"), big = By(@"", @"Technik B");
    big.followers = 10;
    let search = [[LWShelfSearch alloc] initWithPodcasts:@[small, big]];
    XCTAssertEqualObjects([search podcastsMatching:@"tech"], (@[big, small]));
}

/// The design allows 100 ms between a letter and its hits, the drawing included.
- (void)testThreeThousandPodcastsAreSearchedInTime {
    let podcasts = [NSMutableArray<LWShelfPodcast *> new];
    for (NSUInteger i = 0; i < 3000; i++) {
        [podcasts addObject:By(@"Somebody with a Name", [NSString stringWithFormat:@"The Evening Conversation Number %lu", i])];
    }
    let search = [[LWShelfSearch alloc] initWithPodcasts:podcasts];
    let start = CFAbsoluteTimeGetCurrent();
    XCTAssertEqual([search podcastsMatching:@"convresation"].count, 3000);
    XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - start, [self timeLimit:0.08]);

    // Neither a pasted page nor a worst case of different words that nearly fit may hold up the app.
    for (NSString *part in @[@"convresation ", @"conversation ", @"convresation nubmer eveinng somebdoy converstaion numbre evneing sombeody "]) {
        let text = [@"" stringByPaddingToLength:100000 withString:part startingAtIndex:0];
        let begin = CFAbsoluteTimeGetCurrent();
        XCTAssertEqual([search podcastsMatching:text].count, 3000, @"%@", part);
        XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - begin, [self timeLimit:0.1], @"%@", part);
    }
}

@end
