//
//  LWShelfWordsTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfState.h"
#import "LWShelfWords.h"
#import "Macros.h"

/// What the shelf says. The texts themselves follow the language of the machine, so only their parts are compared.
@interface LWShelfWordsTests : XCTestCase
@property (nonatomic, strong) LWShelfPodcast *podcast;
@property (nonatomic, strong) NSDate *now;
@end

@implementation LWShelfWordsTests

- (void)setUp {
    self.now = [NSDate dateWithTimeIntervalSince1970:1000000];
    self.podcast = [[LWShelfPodcast alloc] initWithIdentifier:@"p" name:@"Chaosradio"];
}

- (void)testAQuietPodcastHasNoNote {
    XCTAssertNil([LWShelfWords noteOfPodcast:self.podcast now:self.now]);
    XCTAssertEqualObjects([LWShelfWords labelOfPodcast:self.podcast now:self.now], @"Chaosradio");
}

- (void)testTheLengthOfABroadcastCountsWholeMinutes {
    self.podcast.broadcast = LWShelfBroadcastLive;
    self.podcast.liveSince = [self.now dateByAddingTimeInterval:-34 * 60 - 59];
    XCTAssertTrue([[LWShelfWords noteOfPodcast:self.podcast now:self.now] containsString:@"34"]);

    self.podcast.liveSince = [self.now dateByAddingTimeInterval:-72 * 60];
    let note = [LWShelfWords noteOfPodcast:self.podcast now:self.now];
    XCTAssertTrue([note containsString:@"1"] && [note containsString:@"12"]);
}

- (void)testAClockThatRunsBehindGivesNoNegativeLength {
    self.podcast.broadcast = LWShelfBroadcastLive;
    self.podcast.liveSince = [self.now dateByAddingTimeInterval:90];
    XCTAssertFalse([[LWShelfWords noteOfPodcast:self.podcast now:self.now] containsString:@"-"]);
}

- (void)testABroadcastWithoutAKnownStartShowsNoLengthButIsStillAnnounced {
    self.podcast.broadcast = LWShelfBroadcastLive;
    XCTAssertNil([LWShelfWords noteOfPodcast:self.podcast now:self.now]);
    XCTAssertGreaterThan([LWShelfWords labelOfPodcast:self.podcast now:self.now].length, @"Chaosradio, ".length);
}

- (void)testTheLabelNamesPodcastBroadcastAndPlaceInThatOrder {
    self.podcast.broadcast = LWShelfBroadcastLive;
    self.podcast.liveSince = [self.now dateByAddingTimeInterval:-8 * 60];
    self.podcast.pinned = YES;
    let parts = [[LWShelfWords labelOfPodcast:self.podcast now:self.now] componentsSeparatedByString:@", "];
    XCTAssertEqual(parts.count, 3U);
    XCTAssertEqualObjects(parts[0], @"Chaosradio");
    XCTAssertTrue([parts[1] containsString:@"8"]);
}

/// The page shows only what the listener has subscribed to.
- (void)testThePageOfTheSubscribedPodcastsIsCalledMine {
    let names = @{@"de": @"Meine Podcasts", @"en": @"My Podcasts"};
    for (NSString *language in names) {
        let bundle = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:language ofType:@"lproj"]];
        XCTAssertEqualObjects([bundle localizedStringForKey:@"My Podcasts" value:nil table:nil], names[language]);
    }
    XCTAssertTrue([names.allValues containsObject:[LWShelfWords nameOfPage:LWShelfPageAllPodcasts]]);
}

- (void)testBothLanguagesHaveEveryText {
    let keys = @[@"%ld min", @"%ld h %ld min", @"Live for %@", @"Live soon", @"Taking a break", @"Fading out", @"Today", @"My Podcasts", @"Browse",
                 @"Search", @"Listen live", @"Subscribe", @"Subscribed", @"Put in Shelf", @"In Shelf", @"Listen", @"Unsubscribe", @"Take out of Shelf",
                 @"Share", @"Website", @"Chat", @"Twitter", @"Listen to %@ live", @"Pause %@", @"Put back", @"Settings", @"Live", @"Pause"];
    for (NSString *language in @[@"de", @"en"]) {
        let bundle = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:language ofType:@"lproj"]];
        for (NSString *key in keys) {
            XCTAssertNotEqualObjects([bundle localizedStringForKey:key value:@"missing" table:nil], @"missing", @"%@: %@", language, key);
        }
    }
}

@end
