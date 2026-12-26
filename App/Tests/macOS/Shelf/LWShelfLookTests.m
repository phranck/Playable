//
//  LWShelfLookTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWAppLanguage.h"
#import "LWChoiceControl.h"
#import "LWEpisode.h"
#import "LWMarkedLabel.h"
#import "LWPodcastTile.h"
#import "LWShelfLists.h"
#import "LWShelfStage.h"
#import "Macros.h"

/**
 Pictures of the shelf for the eye.

 They take a while and prove nothing by themselves, so they run only on request:

     TEST_RUNNER_SHELF_PICTURES=1 Scripts/run-tests.sh LWShelfLookTests
 */
@interface LWShelfLookTests : XCTestCase
@end

@implementation LWShelfLookTests

- (void)setUp {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");
}

- (void)testEverySizeAndNumberInBothAppearances {
    let sizes = @[@[@1080, @680], @[@1480, @900], @[@2200, @1300]];
    for (NSArray<NSNumber *> *size in sizes) for (NSNumber *count in @[@0, @3, @20, @200]) for (NSNumber *isDark in @[@NO, @YES]) {
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue)
                                         subscriptions:count.unsignedIntegerValue dark:isDark.boolValue];
        [stage keep:[NSString stringWithFormat:@"%@-%@-%@", size[0], count, isDark.boolValue ? @"dark" : @"light"]];
        [stage close];
    }
}

/// The books at rest, with one on air and with one open.
- (void)testFewAndManyBooks {
    for (NSArray<NSNumber *> *size in @[@[@1080, @680], @[@1480, @900]]) for (NSNumber *isDark in @[@NO, @YES]) for (NSNumber *count in @[@2, @5, @9, @14, @20, @40]) {
        let example = [LWShelfExample exampleWithSubscriptions:count.unsignedIntegerValue];
        for (LWShelfPodcast *podcast in example.podcasts) podcast.broadcast = LWShelfBroadcastNone;
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue) example:example dark:isDark.boolValue];
        NSString *name = [NSString stringWithFormat:@"%@-%@-%02d", size[0], isDark.boolValue ? @"dark" : @"light", count.intValue];
        [stage keep:[name stringByAppendingString:@"-quiet"]];
        let live = stage.shelf.state.books[stage.shelf.state.books.count / 2];
        live.broadcast = LWShelfBroadcastLive;
        live.liveSince = [NSDate dateWithTimeIntervalSinceNow:-72 * 60];
        [example announceChange];
        [stage wait:1.8];
        [stage keep:[name stringByAppendingString:@"-live"]];
        [stage.shelf toggleBook:stage.shelf.state.books[1].identifier];
        [stage wait:2];
        [stage keep:[name stringByAppendingString:@"-open"]];
        [stage close];
    }
}

- (NSArray<NSString *> *)textsIn:(NSView *)view ofStage:(LWShelfStage *)stage {
    let texts = [[stage viewsOfClass:NSTextField.class in:view] valueForKey:@"stringValue"];
    return [texts arrayByAddingObjectsFromArray:[[stage viewsOfClass:LWMarkedLabel.class in:view] valueForKey:@"stringValue"]];
}

/// Checks that a page tells what its picture is kept for.
- (void)assertPage:(LWShelfPage)page ofStage:(LWShelfStage *)stage {
    if (page == LWShelfPageToday) {
        let number = @([LWShelfLists podcastsOnAirAmong:stage.example.podcasts].count);
        XCTAssertGreaterThan(number.integerValue, 0);
        let heading = [NSString stringWithFormat:NSLocalizedString(@"%@ live now", nil), number];
        XCTAssertTrue([[self textsIn:stage.sheet ofStage:stage] containsObject:heading], @"%@", heading);
        return;
    }
    LWPodcastTile *tile = [stage viewsOfClass:LWPodcastTile.class in:stage.sheet].firstObject;
    XCTAssertNotNil(tile);
    XCTAssertEqual(tile.subscribe.layer.opacity, 1, @"The pointer is over it");
    for (LWPodcastTile *each in [stage viewsOfClass:LWPodcastTile.class in:stage.sheet]) if (each.podcast.followers > tile.podcast.followers) tile = each;
    XCTAssertGreaterThan(tile.podcast.followers, 0);
    let followers = [LWAppLanguage textOfNumber:@(tile.podcast.followers) style:NSNumberFormatterDecimalStyle];
    let texts = [self textsIn:tile ofStage:stage];
    XCTAssertTrue([[texts componentsJoinedByString:@"\n"] containsString:followers], @"%@ in %@", followers, texts);
}

/// What the pages and the front of a book tell about podcasts, and the pages without any.
- (void)testWhatIsToldAboutPodcasts {
    [LWAppLanguage useLanguages:@[@"de"] inBundle:NSBundle.mainBundle];
    for (NSNumber *isDark in @[@NO, @YES]) {
        NSString *end = isDark.boolValue ? @"-dark" : @"-light";
        let example = [LWShelfExample exampleWithSubscriptions:14 others:40];
        [example addEpisodes:40 toPodcast:@"p5"];
        for (LWShelfPodcast *podcast in example.podcasts) {
            podcast.twitter = [NSURL URLWithString:@"https://example.com/social"];
            podcast.chat = [NSURL URLWithString:@"https://example.com/chat"];
        }
        var stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:example dark:isDark.boolValue];
        for (NSNumber *page in @[@(LWShelfPageToday), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse)]) {
            [stage.shelf togglePage:page.integerValue];
            [stage wait:1.2];
            if (page.integerValue == LWShelfPageBrowse) {
                ((LWChoiceControl *)[stage viewsOfClass:LWChoiceControl.class in:stage.sheet].lastObject).choose(1);
                [stage wait:0.8];
            }
            [((LWPodcastTile *)[stage viewsOfClass:LWPodcastTile.class in:stage.sheet].firstObject).hotspot pointerIsOver:YES down:NO];
            [stage wait:0.4];
            [stage keep:[NSString stringWithFormat:@"podcasts-page-%@%@", page, end]];
            [self assertPage:page.integerValue ofStage:stage];
        }
        for (NSString *podcast in @[@"p0", @"p4", @"p5"]) {
            [stage.shelf toggleBook:podcast];
            [stage wait:2];
            [stage keep:[NSString stringWithFormat:@"podcasts-book-%@%@", podcast, end]];
            let labels = [stage.booksOutside.lastObject.hotspots valueForKey:@"accessibilityLabel"];
            for (NSString *link in @[@"Website", @"Twitter", @"Chat"]) XCTAssertTrue([labels containsObject:NSLocalizedString(link, nil)], @"%@ of %@: %@", link, podcast, labels);
        }
        [stage close];

        let empty = [LWShelfExample exampleWithSubscriptions:0 others:3];
        for (LWShelfPodcast *podcast in empty.podcasts) podcast.broadcast = LWShelfBroadcastNone;
        stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:empty dark:isDark.boolValue];
        [stage.shelf togglePage:LWShelfPageAllPodcasts];
        [stage wait:1.2];
        [stage keep:[@"podcasts-empty" stringByAppendingString:end]];
        XCTAssertTrue([[self textsIn:stage.sheet ofStage:stage] containsObject:NSLocalizedString(@"No subscriptions yet", nil)]);
        empty.supply = LWShelfSupplyUnreachable;
        [empty announceChange];
        [stage wait:0.8];
        [stage keep:[@"podcasts-empty-server" stringByAppendingString:end]];
        XCTAssertTrue([[self textsIn:stage.sheet ofStage:stage] containsObject:NSLocalizedString(@"Playable cannot reach its server", nil)]);
        [stage close];
    }
    [LWAppLanguage useLanguages:@[@"en"] inBundle:NSBundle.mainBundle];
}

- (void)testAScrolledRow {
    for (NSNumber *isDark in @[@NO, @YES]) {
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1080, 680) subscriptions:20 dark:isDark.boolValue];
        [stage.row showBook:stage.bookSpines[17].podcast.identifier animated:NO];
        [stage wait:0.5];
        [stage keep:[NSString stringWithFormat:@"scrolled-%@", isDark.boolValue ? @"dark" : @"light"]];
        [stage close];
    }
}

- (void)testEverySheet {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:16 dark:NO];
    for (LWShelfPage page = LWShelfPageToday; page <= LWShelfPageSearch; page++) {
        [stage.shelf togglePage:page];
        [stage wait:1];
        [stage keep:[NSString stringWithFormat:@"sheet-%ld", page]];
    }
    [stage close];
}

- (void)testABookOnItsWay {
    for (NSNumber *isDark in @[@NO, @YES]) {
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:16 dark:isDark.boolValue];
        [stage.shelf toggleBook:@"p1"];
        for (NSUInteger i = 0; i < 6; i++) {
            [stage wait:i == 5 ? 0.6 : 0.13];
            [stage keep:[NSString stringWithFormat:@"book-%@-%lu", isDark.boolValue ? @"dark" : @"light", i]];
        }
        [stage close];
    }
}

- (void)testABookBelowThePointer {
    let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) subscriptions:9 dark:NO];
    [[stage spineOf:@"p7"].spine pointerIsOver:YES down:NO];
    [stage wait:0.4];
    [stage keep:@"hover"];
    [stage close];
}

- (void)testTheEpisodesOnAFront {
    for (NSArray<NSNumber *> *size in @[@[@1080, @680], @[@1240, @760], @[@1480, @900]]) for (NSNumber *isDark in @[@NO, @YES]) for (NSString *language in @[@"de", @"en"]) {
        [LWAppLanguage useLanguages:@[language] inBundle:NSBundle.mainBundle];
        let example = [LWShelfExample exampleWithSubscriptions:12];
        example.providesPages = YES;
        for (NSString *podcast in @[@"p1", @"p4"]) [example addEpisodes:312 toPodcast:podcast];
        example.chapters = @[[[LWEpisodeChapter alloc] initWithStart:0 title:@"Begrüßung" address:nil], [[LWEpisodeChapter alloc] initWithStart:372 title:@"Im Keller" address:nil],
                             [[LWEpisodeChapter alloc] initWithStart:3671 title:@"Was der Vermieter unterschreiben muss" address:nil]];
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue) example:example dark:isDark.boolValue];
        stage.shelf.prefersNoMotion = NO;
        NSString *name = [NSString stringWithFormat:@"episodes-%@-%@-%@", size[0], isDark.boolValue ? @"dark" : @"light", language];
        [stage.shelf toggleBook:@"p4"];
        if (size[0].intValue == 1480) for (NSUInteger i = 0; i < 4; i++) {
            [stage wait:0.13];
            [stage keep:[NSString stringWithFormat:@"%@-way-%lu", name, i]];
        }
        [stage wait:1.5];
        [stage keep:[name stringByAppendingString:@"-list"]];
        [stage.shelf openEpisode:example.episodes[@"p4"][1].number ofPodcast:@"p4"];
        [stage wait:0.25];
        [stage keep:[name stringByAppendingString:@"-coming"]];
        [stage wait:1];
        [stage keep:[name stringByAppendingString:@"-sheet"]];
        [stage.shelf openEpisode:example.episodes[@"p1"][0].number ofPodcast:@"p1"];
        [stage wait:2.5];
        [stage keep:[name stringByAppendingString:@"-live"]];
        [stage close];
    }
    [LWAppLanguage useLanguages:@[@"en"] inBundle:NSBundle.mainBundle];
}

- (void)testTodayWithEpisodes {
    for (NSArray<NSNumber *> *size in @[@[@1080, @680], @[@1480, @900]]) for (NSNumber *isDark in @[@NO, @YES]) for (NSString *language in @[@"de", @"en"]) {
        [LWAppLanguage useLanguages:@[language] inBundle:NSBundle.mainBundle];
        let example = [LWShelfExample exampleWithSubscriptions:14 others:8];
        for (NSString *podcast in @[@"p4", @"p5", @"p8", @"p11"]) [example addEpisodes:12 toPodcast:podcast];
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue) example:example dark:isDark.boolValue];
        NSString *name = [NSString stringWithFormat:@"today-%@-%@-%@", size[0], isDark.boolValue ? @"dark" : @"light", language];
        [stage wait:1];
        [stage keep:[name stringByAppendingString:@"-shelf"]];
        [stage.shelf togglePage:LWShelfPageToday];
        [stage wait:1.5];
        [stage keep:name];
        for (NSArray<LWEpisode *> *episodes in example.episodes.allValues) for (LWEpisode *episode in episodes) {
            episode.heard = YES;
            episode.position = 0;
        }
        for (LWShelfPodcast *podcast in example.podcasts) podcast.broadcast = LWShelfBroadcastNone;
        [example announceChange];
        [stage wait:0.8];
        [stage keep:[name stringByAppendingString:@"-heard"]];
        [stage close];
    }
    [LWAppLanguage useLanguages:@[@"en"] inBundle:NSBundle.mainBundle];
}

- (void)testTheChoiceOfADigit {
    for (NSArray<NSNumber *> *size in @[@[@1080, @680], @[@1480, @900]]) for (NSNumber *isDark in @[@NO, @YES]) {
        let example = [LWShelfExample exampleWithSubscriptions:12];
        example.providesPages = YES;
        example.podcasts[1].pinned = YES;
        example.digits[@4] = @"p1";
        let stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(size[0].doubleValue, size[1].doubleValue) example:example dark:isDark.boolValue];
        [stage.shelf toggleBook:@"p1"];
        [stage wait:1.5];
        NSString *name = [NSString stringWithFormat:@"digit-%@-%@", size[0], isDark.boolValue ? @"dark" : @"light"];
        [stage keep:name];
        [stage.booksOutside.firstObject.hotspots[3] accessibilityPerformPress];
        [stage wait:0.8];
        [stage keep:[name stringByAppendingString:@"-choice"]];
        [stage close];
    }
}

@end
