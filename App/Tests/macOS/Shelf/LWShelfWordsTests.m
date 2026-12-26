//
//  LWShelfWordsTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWShelfState.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSString+Playable.h"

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

/// The texts for listeners come from Podlive.
- (void)testABroadcastTellsHowManyListen {
    NSString *(^listening)(NSInteger) = ^(NSInteger count) {
        return [NSString stringWithFormat:count == 1 ? NSString.listenerCountSingularFormatString : NSString.listenerCountPluralFormatString, (long)count];
    };
    self.podcast.broadcast = LWShelfBroadcastLive;
    self.podcast.liveSince = [self.now dateByAddingTimeInterval:-8 * 60];
    let withoutNumber = [LWShelfWords broadcastOfPodcast:self.podcast now:self.now];
    XCTAssertEqualObjects(withoutNumber, [LWShelfWords noteOfPodcast:self.podcast now:self.now]);

    for (NSNumber *count in @[@1, @12]) {
        self.podcast.listeners = count.integerValue;
        let text = listening(count.integerValue);
        XCTAssertEqualObjects([LWShelfWords broadcastOfPodcast:self.podcast now:self.now], ([@[withoutNumber, text] componentsJoinedByString:@", "]));
        XCTAssertTrue([[LWShelfWords factsOfPodcast:self.podcast now:self.now] containsString:text]);
        XCTAssertTrue([[LWShelfWords labelOfPodcast:self.podcast now:self.now] containsString:text], @"VoiceOver says it as well");
    }
    self.podcast.broadcast = LWShelfBroadcastNone;
    XCTAssertNil([LWShelfWords broadcastOfPodcast:self.podcast now:self.now]);
    XCTAssertFalse([[LWShelfWords factsOfPodcast:self.podcast now:self.now] containsString:listening(12)], @"Nobody listens to silence");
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
                 @"Share", @"Website", @"Chat", @"Twitter", @"Listen to %@ live", @"Pause %@", @"Put back", @"Settings", @"Live", @"Pause", @"%@ live now"];
    for (NSString *language in @[@"de", @"en"]) {
        let bundle = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:language ofType:@"lproj"]];
        for (NSString *key in keys) {
            XCTAssertNotEqualObjects([bundle localizedStringForKey:key value:@"missing" table:nil], @"missing", @"%@: %@", language, key);
        }
    }
}

@end
