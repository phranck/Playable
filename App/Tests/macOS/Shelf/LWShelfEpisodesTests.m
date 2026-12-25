//
//  LWShelfEpisodesTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWEpisodeList.h"
#import "LWEpisodeSheet.h"
#import "LWEpisodeText.h"
#import "LWEpisodesPage.h"
#import "LWPillButton.h"
#import "LWShelfStage.h"
#import "Macros.h"

/// The episodes on the front of a book and the second sheet, in a window that nobody sees.
@interface LWShelfEpisodesTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@end

@implementation LWShelfEpisodesTests

- (void)setUp { [self openSize:CGSizeMake(1480, 900)]; }
- (void)tearDown { [self.stage close]; }

- (void)openSize:(CGSize)size {
    [self.stage close];
    let example = [LWShelfExample exampleWithSubscriptions:12];
    [example addEpisodes:60 toPodcast:@"p4"];
    [example addEpisodes:3 toPodcast:@"p7"];
    example.chapters = @[[[LWEpisodeChapter alloc] initWithStart:0 title:@"Begrüßung" address:nil], [[LWEpisodeChapter alloc] initWithStart:80 title:@"Im Keller" address:nil]];
    self.stage = [[LWShelfStage alloc] initWithSize:size example:example dark:NO];
    self.stage.shelf.prefersNoMotion = NO;
}

/// Waits until something is so, at most three seconds.
- (BOOL)waitFor:(BOOL (^)(void))condition {
    for (NSUInteger i = 0; i < 300 && !condition(); i++) [self.stage wait:0.01];
    return condition();
}

- (LWBookView *)book { return self.stage.booksOutside.lastObject; }
- (LWEpisodesPage *)page { return (LWEpisodesPage *)self.book.contents; }
- (LWEpisodeSheet *)sheet { return (LWEpisodeSheet *)self.book.sheet; }
- (NSArray<LWEpisodeRow *> *)rows { return [self.stage viewsOfClass:LWEpisodeRow.class in:self.page]; }
- (int64_t)openEpisode { return self.stage.shelf.state.openEpisode; }

- (void)pullOut:(NSString *)identifier {
    [[self.stage spineOf:identifier].spine accessibilityPerformPress];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1 && self.book.isStanding && self.page.episodes; }]);
}

- (void)openRow:(NSUInteger)index {
    let number = self.page.shownEpisodes[index].number;
    [self.rows[index] accessibilityPerformPress];
    XCTAssertTrue([self waitFor:^BOOL{ return self.sheet.episode.number == number; }]);
    [self.stage wait:0.7];
}

- (NSPoint)middleOf:(NSView *)view { return [view convertPoint:NSMakePoint(NSMidX(view.bounds), NSMidY(view.bounds)) toView:nil]; }
- (NSRect)placeOf:(NSView *)view { return [view convertRect:view.bounds toView:self.stage.shelf]; }

// MARK: - The list

- (void)testTheFrontCarriesTheEpisodesFromTheFirstMoment {
    [[self.stage spineOf:@"p4"].spine accessibilityPerformPress];
    XCTAssertTrue([self waitFor:^BOOL{ return self.page.episodes.count == 60; }]);
    XCTAssertFalse(self.book.isStanding);
    XCTAssertTrue([self waitFor:^BOOL{ return self.book.isStanding; }]);
    let place = [self placeOf:self.page];
    XCTAssertTrue(NSContainsRect(self.book.place, place));
    XCTAssertGreaterThanOrEqual(NSMinX(place), CGRectGetMinX(self.book.place) + 34);
    XCTAssertGreaterThan(NSHeight(self.page.frame), 500);
    XCTAssertEqual(self.rows.firstObject.window, self.stage.window);
}

- (void)testAPodcastWithoutAFeedKeepsThePlainFront {
    [[self.stage spineOf:@"p5"].spine accessibilityPerformPress];
    XCTAssertTrue([self waitFor:^BOOL{ return self.book.isStanding; }]);
    XCTAssertNil(self.page);
    XCTAssertTrue(CGRectIsEmpty(self.book.contentsPlace));
}

- (void)testNothingOnAMovingBookCanBePressed {
    [self pullOut:@"p4"];
    let point = [self middleOf:self.rows[2]];
    [[self.stage spineOf:@"p4"].spine accessibilityPerformPress];
    [self.stage wait:0.05];
    [self.stage clickAt:point];
    XCTAssertEqual(self.openEpisode, 0);
}

- (void)testTheListKeepsItsPlaceWhenTheFrontIsPaintedAnew {
    [self pullOut:@"p4"];
    let page = self.page;
    page.filter = 1;
    self.stage.example.podcasts = self.stage.example.podcasts;
    [self.stage.shelf setFrameSize:NSMakeSize(1480, 860)];
    [self.stage wait:0.4];
    XCTAssertEqual(self.page, page);
    XCTAssertEqual(page.filter, 1);
    XCTAssertEqualWithAccuracy(NSHeight(page.frame), CGRectGetHeight(self.book.contentsPlace), 0.5);
}

- (void)testTheEpisodesLeaveWithTheBook {
    __weak LWEpisodesPage *page;
    @autoreleasepool {
        [self pullOut:@"p4"];
        page = self.page;
        [self openRow:0];
        [self.book.hotspots.lastObject accessibilityPerformPress];
        XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 0; }]);
        [self.stage wait:0.8];
    }
    XCTAssertNil(page);
    XCTAssertNil(self.stage.shelf.state.openBook);
}

// MARK: - The second sheet

- (void)testAClickOnAnEpisodeBringsTheSecondSheetAndAnotherOneTakesItAway {
    [self pullOut:@"p4"];
    [self.stage clickAt:[self middleOf:self.rows[1]]];
    XCTAssertTrue([self waitFor:^BOOL{ return self.sheet != nil; }]);
    [self.stage wait:0.7];
    let episode = self.stage.example.episodes[@"p4"][1];
    XCTAssertEqual(self.openEpisode, episode.number);
    XCTAssertEqualObjects(self.sheet.heading.accessibilityLabel, episode.title);
    XCTAssertEqual(self.page.chosen, episode.number);
    XCTAssertEqualWithAccuracy(NSMinX([self placeOf:self.sheet]), CGRectGetMaxX(self.book.place), 0.5);
    XCTAssertLessThanOrEqual(NSMaxX([self placeOf:self.sheet]), 1480 - 20);

    [self.stage clickAt:[self middleOf:self.rows[1]]];
    XCTAssertNil(self.sheet);
    XCTAssertEqual(self.openEpisode, 0);
    XCTAssertTrue(self.book.isOut);
}

- (void)testAnotherEpisodeStaysOnTheSameSheet {
    [self pullOut:@"p4"];
    [self openRow:0];
    let sheet = self.sheet;
    let place = [self placeOf:sheet];
    [self openRow:3];
    XCTAssertEqual(self.sheet, sheet);
    XCTAssertTrue(NSEqualRects([self placeOf:sheet], place));
}

- (void)testEscapeClosesTheSheetAndThenTheBook {
    [self pullOut:@"p4"];
    [self openRow:0];
    [self.stage press:@"\x1b" modifiers:0];
    XCTAssertEqual(self.openEpisode, 0);
    XCTAssertTrue(self.book.isOut);
    [self.stage press:@"\x1b" modifiers:0];
    XCTAssertFalse(self.book.isOut);
}

- (void)testAPodcastAndItsEpisodeOpenTogether {
    let episode = self.stage.example.episodes[@"p7"][0];
    [self.stage.shelf openEpisode:episode.number ofPodcast:@"p7"];
    XCTAssertTrue([self waitFor:^BOOL{ return self.sheet.episode.number == episode.number; }]);
    XCTAssertTrue(self.book.isStanding);
    XCTAssertEqualObjects(self.book.spine.podcast.identifier, @"p7");
}

- (void)testAnotherBookTakesTheSheetAway {
    [self pullOut:@"p4"];
    [self openRow:0];
    [[self.stage spineOf:@"p7"].spine accessibilityPerformPress];
    XCTAssertTrue([self waitFor:^BOOL{ return self.stage.booksOutside.count == 1 && [self.book.spine.podcast.identifier isEqualToString:@"p7"] && self.book.isStanding; }]);
    XCTAssertNil(self.sheet);
    XCTAssertEqual(self.openEpisode, 0);
}

- (void)testAnEpisodeThatIsGoneClosesTheSheet {
    [self pullOut:@"p4"];
    [self.stage.shelf openEpisode:4711 ofPodcast:@"p4"];
    XCTAssertTrue([self waitFor:^BOOL{ return self.openEpisode == 0; }]);
    XCTAssertNil(self.sheet);
}

- (void)testTheSheetPlaysTheEpisodeAndItsChapters {
    [self pullOut:@"p4"];
    [self openRow:0];
    let number = self.sheet.episode.number;
    let requests = self.stage.example.requests;
    let listen = (LWPillButton *)[self.stage viewsOfClass:LWPillButton.class in:self.sheet].firstObject;
    XCTAssertEqualObjects(listen.accessibilityLabel, NSLocalizedString(@"Listen", nil));
    [listen accessibilityPerformPress];
    XCTAssertEqualObjects(requests.lastObject, ([NSString stringWithFormat:@"episode %lld", number]));

    let chapters = [self.stage viewsOfClass:NSClassFromString(@"LWEpisodeChapterRow") in:self.sheet];
    XCTAssertEqual(chapters.count, 2U);
    [chapters.lastObject accessibilityPerformPress];
    XCTAssertEqualObjects(requests.lastObject, ([NSString stringWithFormat:@"episode %lld from 80", number]));

    self.stage.example.listeningEpisode = number;
    [self.stage.example announceChange];
    XCTAssertTrue([self waitFor:^BOOL{ return [listen.accessibilityLabel isEqualToString:NSLocalizedString(@"Pause", nil)]; }]);
    XCTAssertEqual(self.page.playing, number);
}

- (void)testALinkIsAnAreaOfItsOwnAndOnlyWebAddressesBecomeOne {
    let text = [[LWEpisodeText alloc] initWithFrame:NSZeroRect];
    let opened = [NSMutableArray<NSURL *> new];
    text.openLink = ^(NSURL *address) { [opened addObject:address]; };
    [text showText:@"Alles steht auf unserer Seite und unter https://example.com/zwei." links:@[
        [[LWEpisodeLink alloc] initWithTitle:@"unserer Seite" address:[NSURL URLWithString:@"https://example.com/eins"]],
        [[LWEpisodeLink alloc] initWithTitle:@"Alles" address:[NSURL URLWithString:@"file:///etc/passwd"]],
        [[LWEpisodeLink alloc] initWithTitle:@"Anderswo" address:[NSURL URLWithString:@"http://example.com/drei"]]
    ]];
    text.frame = NSMakeRect(0, 0, 300, [text heightForWidth:300]);
    let links = [self.stage viewsOfClass:LWShelfHotspot.class in:text];
    XCTAssertEqualObjects([links valueForKey:@"accessibilityLabel"], (@[@"unserer Seite", @"https://example.com/zwei", @"Anderswo"]));
    for (LWShelfHotspot *link in links) {
        XCTAssertGreaterThanOrEqual(NSHeight(link.frame), 28);
        [link accessibilityPerformPress];
    }
    XCTAssertEqualObjects([opened valueForKey:@"absoluteString"], (@[@"https://example.com/eins", @"https://example.com/zwei", @"http://example.com/drei"]));
}

/// A description of this many paragraphs, each with a link, and all these links.
- (NSString *)textOf:(NSUInteger)paragraphs links:(NSMutableArray<LWEpisodeLink *> *)links {
    let text = [NSMutableString new];
    for (NSUInteger i = 0; i < paragraphs; i++) {
        [text appendFormat:@"%@Heute reden wir über vieles und auch über das Thema %lu, siehe Seite %lu.", i ? @"\n\n" : @"", i, i];
        [links addObject:[[LWEpisodeLink alloc] initWithTitle:[NSString stringWithFormat:@"Seite %lu", i]
                                                      address:[NSURL URLWithString:[NSString stringWithFormat:@"https://example.com/%lu", i]]]];
    }
    [links addObject:[[LWEpisodeLink alloc] initWithTitle:@"Anderswo" address:[NSURL URLWithString:@"https://example.com/last"]]];
    return text;
}

- (void)testALongTextArrivesInPiecesAndLooksLikeAWhole {
    let links = [NSMutableArray<LWEpisodeLink *> new];
    let string = [self textOf:200 links:links];
    let text = [[LWEpisodeText alloc] initWithFrame:NSZeroRect];
    var grown = 0UL;
    __block NSUInteger *steps = &grown;
    text.didGrow = ^{ (*steps)++; };
    [text showText:string links:links];
    let first = [text heightForWidth:500];
    XCTAssertFalse(text.isWhole);
    XCTAssertGreaterThan(first, 900, @"more than a window shows");
    XCTAssertLessThan(first, 4000);
    text.frame = NSMakeRect(0, 0, 500, first);
    let seen = [[self.stage viewsOfClass:LWShelfHotspot.class in:text] valueForKey:@"frame"];

    XCTAssertTrue([self waitFor:^BOOL{ return text.isWhole; }]);
    XCTAssertGreaterThan(grown, 1UL);
    let height = [text heightForWidth:500];
    text.frame = NSMakeRect(0, 0, 500, height);
    let found = [self.stage viewsOfClass:LWShelfHotspot.class in:text];
    XCTAssertEqual(found.count, links.count);
    XCTAssertEqualObjects([NSSet setWithArray:[found valueForKey:@"accessibilityLabel"]], [NSSet setWithArray:[links valueForKey:@"title"]]);
    XCTAssertEqualObjects([[found subarrayWithRange:NSMakeRange(0, [seen count])] valueForKey:@"frame"], seen, @"what was seen first did not move");

    // The same text set at once.
    let whole = [string stringByAppendingString:@"\n\nAnderswo"];
    let style = NSMutableParagraphStyle.new;
    style.minimumLineHeight = style.maximumLineHeight = 24;
    let storage = [[NSTextStorage alloc] initWithString:whole attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:16], NSParagraphStyleAttributeName: style}];
    let lines = NSLayoutManager.new;
    let room = [[NSTextContainer alloc] initWithSize:NSMakeSize(500, CGFLOAT_MAX)];
    room.lineFragmentPadding = 0;
    [lines addTextContainer:room];
    [storage addLayoutManager:lines];
    [lines ensureLayoutForTextContainer:room];
    XCTAssertEqualWithAccuracy(height, NSHeight([lines usedRectForTextContainer:room]), 1);
}

- (void)testAnotherTextEndsTheLongOneBefore {
    let links = [NSMutableArray<LWEpisodeLink *> new];
    let text = [[LWEpisodeText alloc] initWithFrame:NSMakeRect(0, 0, 500, 100)];
    [text showText:[self textOf:200 links:links] links:links];
    [text showText:@"Kurz" links:@[]];
    XCTAssertTrue(text.isWhole);
    [self.stage wait:0.5];
    XCTAssertEqual([text heightForWidth:500], 24);
}

- (void)testTheChaptersWaitForTheWholeTextAboveThem {
    let links = [NSMutableArray<LWEpisodeLink *> new];
    let episode = LWEpisode.new;
    episode.number = 1;
    episode.title = @"Lang";
    episode.text = [self textOf:200 links:links];
    episode.links = links;
    let sheet = [[LWEpisodeSheet alloc] initWithFrame:NSMakeRect(0, 0, 560, 800)];
    [sheet showEpisode:episode];
    [sheet showChapters:self.stage.example.chapters];
    let rows = ^{ return [self.stage viewsOfClass:NSClassFromString(@"LWEpisodeChapterRow") in:sheet]; };
    XCTAssertEqual(rows().count, 0U);
    XCTAssertTrue([self waitFor:^BOOL{ return rows().count == 2; }]);
    let text = [self.stage viewsOfClass:LWEpisodeText.class in:sheet].firstObject;
    XCTAssertGreaterThan(NSMinY(rows().firstObject.frame), NSMaxY(text.frame));
}

// MARK: - The keyboard

- (void)testTheArrowsChooseAndReturnPlays {
    [self pullOut:@"p4"];
    let episodes = self.page.shownEpisodes;
    [self.stage press:@"\uF701" modifiers:0];
    XCTAssertEqual(self.openEpisode, episodes[0].number);
    [self.stage press:@"\uF701" modifiers:0];
    XCTAssertEqual(self.openEpisode, episodes[1].number);
    [self.stage press:@"\uF700" modifiers:0];
    XCTAssertEqual(self.openEpisode, episodes[0].number);
    [self.stage press:@"\r" modifiers:0];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, ([NSString stringWithFormat:@"episode %lld", episodes[0].number]));
}

// MARK: - Narrow windows

- (void)testInANarrowWindowTheEpisodeTakesThePlaceOfTheList {
    [self openSize:CGSizeMake(1080, 680)];
    [self pullOut:@"p4"];
    let number = self.page.shownEpisodes[1].number;
    [self openRow:1];
    XCTAssertTrue(self.page.isHidden);
    XCTAssertTrue(NSEqualRects(NSIntegralRect([self placeOf:self.sheet]), NSIntegralRect(NSOffsetRect(self.book.contentsPlace, NSMinX(self.book.place), NSMinY(self.book.place)))));
    XCTAssertEqual(self.stage.window.firstResponder, self.sheet.heading);

    [self.stage press:@"\x1b" modifiers:0];
    XCTAssertFalse(self.page.isHidden);
    XCTAssertTrue([self.stage.window.firstResponder isKindOfClass:LWEpisodeRow.class]);
    XCTAssertEqual(self.page.shownEpisodes[1].number, number);
}

- (void)testInAMediumWindowTheEpisodeLiesOverTheRightHalfOfTheList {
    [self openSize:CGSizeMake(1240, 760)];
    [self pullOut:@"p4"];
    [self openRow:1];
    XCTAssertFalse(self.page.isHidden);
    let list = [self placeOf:self.page], sheet = [self placeOf:self.sheet];
    XCTAssertGreaterThan(NSMinX(sheet), NSMidX(list) - 40);
    XCTAssertLessThan(NSMinX(sheet), NSMaxX(list));
}

// MARK: - The window

- (void)testListAndSheetMoveTheWindow {
    [self pullOut:@"p4"];
    [self openRow:0];
    let sheet = [self placeOf:self.sheet];
    let shelf = self.stage.shelf;
    let points = @[[NSValue valueWithPoint:[self middleOf:self.rows[2]]], [NSValue valueWithPoint:[shelf convertPoint:NSMakePoint(NSMidX(sheet), NSMaxY(sheet) - 12) toView:nil]]];
    for (NSValue *point in points) {
        let before = self.stage.drags.count;
        [self.stage dragFrom:point.pointValue];
        XCTAssertEqual(self.stage.drags.count, before + 1);
    }
    XCTAssertEqual(self.openEpisode, self.page.shownEpisodes[0].number);
}

@end
