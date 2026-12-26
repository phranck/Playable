//
//  LWShelfPagesTests.m
//  Today, all podcasts, browsing and searching inside the shelf.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWAppLanguage.h"
#import "LWContentUnavailableView.h"
#import "LWShelfLettering.h"
#import "NSFont+Playable.h"
#import "LWChoiceControl.h"
#import "LWEpisodeRow.h"
#import "LWCoverPalette.h"
#import "LWLiveCard.h"
#import "LWMarkedLabel.h"
#import "LWPillButton.h"
#import "LWPodcastGrid.h"
#import "LWPodcastRow.h"
#import "LWPodcastTile.h"
#import "LWSearchSheet.h"
#import "LWShelfLayout.h"
#import "LWShelfLists.h"
#import "LWShelfNotice.h"
#import "LWShelfPictures.h"
#import "LWShelfSearch.h"
#import "LWShelfMotion.h"
#import "LWShelfStage.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "NSString+Playable.h"
#import "NSTextField+Shelf.h"
#import "NSTextField+Tools.h"
#import "XCTestCase+Playable.h"

@interface LWShelfPagesTests : XCTestCase
@property (nonatomic, strong) LWShelfStage *stage;
@end

@implementation LWShelfPagesTests

- (void)tearDown {
    [self.stage close];
    self.stage = nil;
}

/// Opens a window whose requests change the podcasts.
- (void)openWithSubscriptions:(NSUInteger)count others:(NSUInteger)others page:(LWShelfPage)page {
    let example = [LWShelfExample exampleWithSubscriptions:count others:others];
    example.obeys = YES;
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:example dark:NO];
    self.stage.shelf.prefersNoMotion = YES;
    if (page != LWShelfPageNone) {
        [self.stage.shelf togglePage:page];
        // A page appears once every picture is painted.
        XCTAssertTrue([self.stage waitFor:^BOOL{ return self.stage.sheet != nil; }]);
    }
    [self.stage wait:0.5];
}

- (NSArray<NSString *> *)identifiersOf:(Class)cellClass {
    return [[self.stage viewsOfClass:cellClass in:self.stage.sheet] valueForKeyPath:@"podcast.identifier"];
}

/// Every text a listener reads in the sheet, one line each.
- (NSString *)texts {
    let labels = [[self.stage viewsOfClass:NSTextField.class in:self.stage.sheet] arrayByAddingObjectsFromArray:[self.stage viewsOfClass:LWMarkedLabel.class in:self.stage.sheet]];
    return [[labels valueForKey:@"stringValue"] componentsJoinedByString:@"\n"];
}

/// The heading above the podcasts that are live.
- (NSString *)headingWithNumber:(NSUInteger)number {
    return [NSString stringWithFormat:NSLocalizedString(@"%@ live now", nil), @(number)];
}

- (LWPillButton *)pillWithTitle:(NSString *)title {
    for (LWPillButton *pill in [self.stage viewsOfClass:LWPillButton.class in:self.stage.sheet]) if ([pill.title isEqualToString:title]) return pill;
    return nil;
}

// MARK: - Today

- (void)testTodayShowsEverythingOnAirAndPlaysItAtOnce {
    [self openWithSubscriptions:5 others:4 page:LWShelfPageToday];
    XCTAssertEqualObjects([NSSet setWithArray:[[self identifiersOf:LWLiveCard.class] subarrayWithRange:NSMakeRange(0, 3)]], ([NSSet setWithObjects:@"p0", @"p1", @"p2", nil]));
    XCTAssertEqual([self identifiersOf:LWLiveCard.class].count, 5);
    LWLiveCard *card = [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet].firstObject;
    XCTAssertEqual(NSWidth(card.frame), 414);
    XCTAssertEqual(NSHeight(card.frame), 96);

    [card.hotspot accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, [@"listen " stringByAppendingString:card.podcast.identifier]);
    XCTAssertTrue(card.isListening);
}

- (void)testTodayTellsHowManyAreLiveAndHowManyListen {
    [self openWithSubscriptions:5 others:4 page:LWShelfPageToday];
    XCTAssertTrue([self.texts containsString:[self headingWithNumber:5]], @"%@", self.texts);
    LWLiveCard *card = [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet].firstObject;
    card.podcast.listeners = 1234;
    [self.stage.example announceChange];
    let text = [NSString stringWithFormat:NSString.listenerCountPluralFormatString, 1234L];
    XCTAssertTrue([self.texts containsString:text], @"%@", self.texts);
    XCTAssertTrue([card.hotspot.accessibilityHelp containsString:text], @"%@", card.hotspot.accessibilityHelp);

    self.stage.example.podcasts[0].broadcast = LWShelfBroadcastNone;
    [self.stage.example announceChange];
    XCTAssertTrue([self.texts containsString:[self headingWithNumber:4]], @"%@", self.texts);
}

- (void)testACardTakesTheColorsOfItsNewBook {
    [self openWithSubscriptions:5 others:0 page:LWShelfPageToday];
    LWLiveCard *card = [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet].firstObject;
    NSString *identifier = card.podcast.identifier;
    XCTAssertTrue([self.stage waitFor:^BOOL{ return card.cover.picture != nil; }]);
    [self.stage wait:0.3];
    let before = [NSColor colorWithCGColor:card.layer.backgroundColor];
    NSString *book;
    for (NSUInteger i = 0; !book; i++) {
        let other = [NSString stringWithFormat:@"book-%lu", i];
        if (book_prefers_light(other.UTF8String) != book_prefers_light(identifier.UTF8String)) book = other;
    }
    [LWCoverPalette.sharedPalette useBook:book forPodcast:identifier];
    [self addTeardownBlock:^{ [LWCoverPalette.sharedPalette useBook:identifier forPodcast:identifier]; }];
    card.podcast.bookID = book;
    [self.stage.example announceChange];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return ![[NSColor colorWithCGColor:card.layer.backgroundColor] isEqual:before]; }]);
}

- (void)testCardsOfTodayPopOutAndInAndTheOthersGlide {
    [self openWithSubscriptions:5 others:0 page:LWShelfPageToday];
    self.stage.shelf.prefersNoMotion = NO;
    let cards = [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet];
    XCTAssertGreaterThan(cards.count, 2U);
    LWLiveCard *first = (LWLiveCard *)cards[0], *second = (LWLiveCard *)cards[1];
    let top = NSMinY(first.frame);
    for (LWLiveCard *card in cards) XCTAssertFalse(LWShelfMoves(card.layer), @"They were there from the start");

    [self.stage.example announceChange];
    for (LWLiveCard *card in cards) XCTAssertFalse(LWShelfMoves(card.layer), @"Nothing came or went");

    let podcast = first.podcast;
    let broadcast = podcast.broadcast;
    podcast.broadcast = LWShelfBroadcastNone;
    [self.stage.example announceChange];
    XCTAssertNotNil(first.superview, @"It leaves where everybody can see it");
    XCTAssertTrue(LWShelfMoves(first.layer));
    XCTAssertTrue(first.hotspot.isHidden, @"Nothing reaches it any more");
    XCTAssertEqual(NSMinY(second.frame), top);
    XCTAssertTrue(LWShelfMoves(second.layer));
    [self.stage waitFor:^BOOL{ return !first.superview && !LWShelfMoves(second.layer); }];
    XCTAssertNil(first.superview);
    XCTAssertFalse(LWShelfMoves(second.layer));

    podcast.broadcast = broadcast;
    [self.stage.example announceChange];
    LWLiveCard *back = nil;
    for (LWLiveCard *card in [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet]) if (card.podcast == podcast) back = card;
    XCTAssertTrue(LWShelfMoves(back.layer));
    XCTAssertFalse(back.hotspot.isHidden);
    [self.stage waitFor:^BOOL{ return !LWShelfMoves(back.layer); }];
    XCTAssertFalse(LWShelfMoves(back.layer));

    self.stage.shelf.prefersNoMotion = YES;
    podcast.broadcast = LWShelfBroadcastNone;
    [self.stage.example announceChange];
    XCTAssertNil(back.superview, @"Without motion it is gone at once");
    XCTAssertFalse(LWShelfMoves(second.layer));
}

- (void)testTodayFollowsABroadcastThatEnds {
    [self openWithSubscriptions:5 others:0 page:LWShelfPageToday];
    for (LWShelfPodcast *podcast in self.stage.example.podcasts) podcast.broadcast = LWShelfBroadcastNone;
    [self.stage.example announceChange];
    XCTAssertEqual([self identifiersOf:LWLiveCard.class].count, 0);
    XCTAssertTrue([self.texts containsString:NSLocalizedString(@"Nobody is live right now", nil)], @"%@", self.texts);
}

/// Opens today with episodes of two podcasts, where nobody is on air.
- (void)openWithEpisodes {
    let example = [LWShelfExample exampleWithSubscriptions:5 others:6];
    example.obeys = YES;
    for (LWShelfPodcast *podcast in example.podcasts) podcast.broadcast = LWShelfBroadcastNone;
    [example addEpisodes:20 toPodcast:@"p3"];
    [example addEpisodes:20 toPodcast:@"p4"];
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:example dark:NO];
    self.stage.shelf.prefersNoMotion = YES;
    [self.stage.shelf togglePage:LWShelfPageToday];
    [self.stage wait:0.5];
}

/// The rows of the episodes from the top down.
- (NSArray<LWEpisodeRow *> *)episodeRows {
    return [[self.stage viewsOfClass:LWEpisodeRow.class in:self.stage.sheet] sortedArrayUsingComparator:^NSComparisonResult(NSView *one, NSView *other) {
        return [@(NSMinY(one.frame)) compare:@(NSMinY(other.frame))];
    }];
}

- (void)testTodayListsStartedAndNewEpisodes {
    [self openWithEpisodes];
    let rows = self.episodeRows;
    // The second episode of each was started, and only the first one is new beside it.
    XCTAssertEqualObjects([rows valueForKeyPath:@"episode.number"], (@[@300019, @400019, @300020, @400020]));
    XCTAssertEqualObjects(rows[1].line, self.stage.example.podcasts[4].name);
    XCTAssertGreaterThan(rows[0].episode.position, 0);
    XCTAssertTrue([rows[1].accessibilityLabel containsString:rows[1].line]);
    for (NSTextField *text in [self.stage viewsOfClass:NSTextField.class in:self.stage.sheet]) {
        XCTAssertFalse([text.stringValue isEqualToString:[self headingWithNumber:0]]);
        if ([text.stringValue isEqualToString:NSLocalizedString(@"New", nil)]) {
            XCTAssertGreaterThan(NSMinY(text.frame), NSMaxY(rows[1].frame));
            XCTAssertLessThan(NSMinY(text.frame), NSMinY(rows[2].frame));
        }
    }

    [rows[2] accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.shelf.state.openBook.identifier, @"p3");
    XCTAssertEqual(self.stage.shelf.state.openEpisode, 300020);
}

- (void)testAnEpisodeLeadsBackToItsRowInToday {
    [self openWithEpisodes];
    let sheet = self.stage.sheet;
    let row = self.episodeRows[2];
    __block NSUInteger openings = 0;
    [row accessibilityPerformPress];
    [self.stage wait:0.6];
    self.stage.shelf.didOpen = ^{ openings++; };
    [self.stage.shelf goBack];
    [self.stage wait:0.6];
    XCTAssertEqualObjects(self.stage.shelf.state.openBook.identifier, @"p3", @"The second sheet is a level of its own");
    XCTAssertEqual(openings, 0, @"Nothing opened, so the large player may stay");
    [self.stage.shelf goBack];
    [self.stage wait:0.6];
    XCTAssertEqual(self.stage.sheet, sheet);
    XCTAssertEqual(openings, 1);
    XCTAssertEqual(self.stage.window.firstResponder, row);

    [row accessibilityPerformPress];
    [self.stage wait:0.6];
    self.stage.booksOutside.lastObject.putBack();
    [self.stage wait:0.6];
    XCTAssertEqual(self.stage.sheet, sheet, @"The cross takes the second sheet along");
}

- (void)testAnEpisodeFillsItsBarInToday {
    [self openWithEpisodes];
    let row = self.episodeRows[2];
    let heard = LWEpisode.new;
    heard.number = 300020;
    heard.position = 600;
    heard.duration = row.episode.duration;
    [self.stage.example noteListeningTo:heard];
    XCTAssertEqual(row.episode.position, 600);
    XCTAssertEqual(self.episodeRows[2], row, @"It stays where it is whilst somebody looks at it");
}

- (void)testTheArrowsWalkThroughToday {
    [self openWithEpisodes];
    let rows = self.episodeRows;
    let down = [NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey];
    [self.stage.window makeFirstResponder:rows[0]];
    [self.stage press:down modifiers:0];
    [self.stage press:down modifiers:0];
    XCTAssertEqual(self.stage.window.firstResponder, rows[2]);
    [self.stage press:@"\r" modifiers:0];
    XCTAssertEqual(self.stage.shelf.state.openEpisode, 300020);
}

- (void)testEpisodesArePaleWithoutAConnection {
    [self openWithEpisodes];
    self.stage.example.supply = LWShelfSupplyOffline;
    [self.stage.example announceChange];
    for (LWEpisodeRow *row in self.episodeRows) XCTAssertTrue(row.isPale);
    XCTAssertTrue([self.texts containsString:NSLocalizedString(@"You are offline.", nil)]);
}

- (void)testWhoeverHeardEverythingGetsThreeSuggestions {
    [self openWithEpisodes];
    for (NSArray<LWEpisode *> *episodes in self.stage.example.episodes.allValues) for (LWEpisode *episode in episodes) {
        episode.heard = YES;
        episode.position = 0;
    }
    [self.stage.example announceChange];
    [self.stage wait:0.1];
    XCTAssertEqual(self.episodeRows.count, 0);
    XCTAssertTrue([self.texts containsString:NSLocalizedString(@"You've heard everything.", nil)]);
    NSArray<LWPodcastRow *> *rows = [self.stage viewsOfClass:LWPodcastRow.class in:self.stage.sheet];
    XCTAssertEqual(rows.count, 3);
    [rows[0].subscribe accessibilityPerformPress];
    [self.stage wait:0.1];
    XCTAssertTrue(rows[0].podcast.isSubscribed);
    XCTAssertEqualObjects([self.stage viewsOfClass:LWPodcastRow.class in:self.stage.sheet], rows, @"Nothing leaves from under the pointer");
}

- (void)testASpineTellsOfNewEpisodes {
    [self openWithEpisodes];
    let spine = [self.stage spineOf:@"p3"];
    XCTAssertEqualObjects(spine.book.note, spine.podcast.latestTitle);
    XCTAssertTrue(spine.book.isShortNote);
    NSString *count = [NSString stringWithFormat:NSLocalizedString(@"%lu new episodes", nil), 2UL];
    XCTAssertTrue([spine.spine.accessibilityLabel containsString:count], @"%@", spine.spine.accessibilityLabel);
    CALayer *circle = [spine valueForKey:@"circle"];
    XCTAssertEqual(circle.opacity, 1);
    XCTAssertEqual(CGRectGetHeight(circle.bounds), 20);
    XCTAssertTrue(spine.listen.isHidden);

    let picture = spine.picture;
    [self.stage.example announceChange];
    [self.stage wait:0.2];
    XCTAssertEqual(spine.picture, picture, @"Nothing is painted again without a reason");

    spine.podcast.newEpisodes = 0;
    spine.podcast.latestTitle = nil;
    [self.stage.example announceChange];
    [self.stage wait:0.4];
    XCTAssertEqual(circle.opacity, 0);
    XCTAssertNil(spine.book.note);
}

- (void)testAFailureSaysWhatIsMissingAndOffersAnotherTry {
    [self openWithSubscriptions:5 others:4 page:LWShelfPageToday];
    self.stage.example.supply = LWShelfSupplyOffline;
    [self.stage.example announceChange];
    XCTAssertTrue([self.texts containsString:NSLocalizedString(@"You are offline", nil)], @"%@", self.texts);
    XCTAssertEqual([self identifiersOf:LWLiveCard.class].count, 0);

    self.stage.example.supply = LWShelfSupplyUnreachable;
    [self.stage.example announceChange];
    XCTAssertTrue([self.texts containsString:NSLocalizedString(@"Playable cannot reach its server", nil)], @"%@", self.texts);
    [[self pillWithTitle:NSLocalizedString(@"Try again", nil)] accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, @"reload");
}

/// The symbol, title and explanation in the middle of an empty page, or `nil`.
- (LWContentUnavailableView *)emptyPage {
    let found = [self.stage viewsOfClass:LWContentUnavailableView.class in:self.stage.sheet];
    XCTAssertLessThan(found.count, 2U);
    return (LWContentUnavailableView *)found.firstObject;
}

- (void)assertEmptyPageWithTitle:(NSString *)title message:(NSString *)message {
    let empty = self.emptyPage;
    XCTAssertNotNil(empty);
    let labels = [[self.stage viewsOfClass:NSTextField.class in:empty] valueForKey:@"stringValue"];
    XCTAssertEqualObjects(labels, (@[NSLocalizedString(title, nil), NSLocalizedString(message, nil)]));
    let fonts = [[self.stage viewsOfClass:NSTextField.class in:empty] valueForKey:@"font"];
    XCTAssertEqualObjects(fonts, (@[[NSFont systemFontOfSize:17 weight:LWShelfStrongWeight], [NSFont systemFontOfSize:13]]), @"The font of the headline above");
    XCTAssertNotNil(((NSImageView *)[self.stage viewsOfClass:NSImageView.class in:empty].firstObject).image);
    let sheet = self.stage.sheet;
    let frame = [sheet convertRect:empty.bounds fromView:empty];
    XCTAssertEqualWithAccuracy(NSMidX(frame), NSMidX(sheet.bounds), 1);
    XCTAssertTrue(NSContainsRect(sheet.bounds, frame));
}

- (void)testTheEmptyPageOfTheOldInterfaceKeepsItsFont {
    for (NSView *view in @[[LWContentUnavailableView viewWithSymbolNamed:@"magnifyingglass" title:@"A" message:@"B"],
                           [LWContentUnavailableView compactViewWithSymbolNamed:@"magnifyingglass" title:@"A" message:@"B"]]) {
        let names = [[view.subviews filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"class == %@", LWPlainLabel.class]] valueForKeyPath:@"font.fontName"];
        XCTAssertEqualObjects(names, (@[NSFont.playableMediumFontName, NSFont.playableRegularFontName]));
    }
}

- (void)testAnEmptyPageSaysWhatBelongsThere {
    [self openWithSubscriptions:0 others:4 page:LWShelfPageAllPodcasts];
    [self assertEmptyPageWithTitle:@"No subscriptions yet" message:@"Podcasts you subscribe to appear here, live or not."];
    XCTAssertTrue([self pillWithTitle:NSLocalizedString(@"Try again", nil)].isHiddenOrHasHiddenAncestor || ![self pillWithTitle:NSLocalizedString(@"Try again", nil)]);

    self.stage.example.podcasts.firstObject.subscribed = YES;
    [self.stage.example announceChange];
    XCTAssertNil(self.emptyPage);
}

- (void)testTheEmptyPageOfTodayStandsWhereThatOfMyPodcastsStands {
    [self openWithSubscriptions:0 others:4 page:LWShelfPageAllPodcasts];
    let middle = NSMidY(self.emptyPage.frame);
    for (LWShelfPodcast *podcast in self.stage.example.podcasts) podcast.broadcast = LWShelfBroadcastNone;
    self.stage.example.podcasts.firstObject.subscribed = YES;
    [self.stage.example announceChange];
    [self.stage.shelf togglePage:LWShelfPageToday];
    [self.stage waitFor:^BOOL{ return self.emptyPage != nil; }];
    [self assertEmptyPageWithTitle:@"Nobody is live right now" message:@"A podcast going on air shows up here."];
    // Today keeps 4 points above its first section.
    XCTAssertEqualWithAccuracy(NSMidY(self.emptyPage.frame), middle, 4);
}

- (void)testTheEmptyPageOfTodayWaitsForTheLastCards {
    [self openWithSubscriptions:5 others:0 page:LWShelfPageToday];
    self.stage.shelf.prefersNoMotion = NO;
    let cards = [self.stage viewsOfClass:LWLiveCard.class in:self.stage.sheet];
    XCTAssertGreaterThan(cards.count, 2U);
    for (LWShelfPodcast *podcast in self.stage.example.podcasts) podcast.broadcast = LWShelfBroadcastNone;
    [self.stage.example announceChange];
    let empty = self.emptyPage;
    XCTAssertNotNil(empty);

    var seenTooEarly = 0.0F;
    while (((NSView *)cards.lastObject).superview) {
        [self.stage wait:0.02];
        if (((NSView *)cards.lastObject).superview) seenTooEarly = MAX(seenTooEarly, empty.layer.presentationLayer.opacity);
    }
    XCTAssertLessThan(seenTooEarly, 0.2F, @"It would stand on top of the cards that leave");
    XCTAssertTrue([self.stage waitFor:^BOOL{ return empty.layer.presentationLayer.opacity == 1; }]);
}

- (void)testAnEmptyPageWithoutAServerOffersAnotherTry {
    [self openWithSubscriptions:0 others:0 page:LWShelfPageBrowse];
    self.stage.example.supply = LWShelfSupplyOffline;
    [self.stage.example announceChange];
    [self assertEmptyPageWithTitle:@"You are offline" message:@"Your podcasts appear here as soon as there is a connection."];

    self.stage.example.supply = LWShelfSupplyUnreachable;
    [self.stage.example announceChange];
    [self assertEmptyPageWithTitle:@"Playable cannot reach its server" message:@"Your podcasts appear here as soon as it answers."];
    let retry = [self pillWithTitle:NSLocalizedString(@"Try again", nil)];
    XCTAssertFalse(retry.isHidden);
    XCTAssertEqualWithAccuracy(NSMidX(retry.frame), NSMidX(self.stage.sheet.bounds), 1);
    XCTAssertFalse(NSIntersectsRect(retry.frame, NSInsetRect(self.emptyPage.frame, 0, 40)), @"It stands below the words");
    [retry accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, @"reload");
}

- (void)testASearchWithoutAHitIsAnEmptyPage {
    [self openWithSubscriptions:3 others:3 page:LWShelfPageSearch];
    XCTAssertNil(self.emptyPage, @"Nobody has searched yet");
    [self.stage.sheet searchFor:@"xyzxyz"];
    [self.stage waitFor:^BOOL{ return self.emptyPage != nil; }];
    [self assertEmptyPageWithTitle:@"Nothing found" message:@"The search looks for the names of podcasts and of the people who make them."];
    [self.stage.sheet searchFor:@"p"];
    [self.stage waitFor:^BOOL{ return !self.emptyPage; }];
    XCTAssertNil(self.emptyPage);
}

- (void)testSpinesAndPagesAgreeWithoutAServer {
    [self openWithSubscriptions:5 others:4 page:LWShelfPageToday];
    self.stage.example.listeningID = @"p1";
    self.stage.example.supply = LWShelfSupplyUnreachable;
    [self.stage.example announceChange];
    [self.stage wait:0.2];
    let live = NSLocalizedString(@"Live", nil);
    XCTAssertFalse([[self.stage spineOf:@"p0"].spine.accessibilityLabel containsString:live], @"%@", [self.stage spineOf:@"p0"].spine.accessibilityLabel);
    XCTAssertTrue([[self.stage spineOf:@"p1"].spine.accessibilityLabel containsString:live], @"What is heard is live");
    XCTAssertEqualObjects([self identifiersOf:LWLiveCard.class], @[@"p1"]);
    XCTAssertTrue([self.texts containsString:NSLocalizedString(@"Playable cannot tell right now whether anybody is live.", nil)], @"%@", self.texts);
}

- (void)testNothingTicksInACoveredWindow {
    [self openWithSubscriptions:5 others:0 page:LWShelfPageToday];
    XCTAssertNotNil([self.stage.sheet valueForKey:@"pulse"]);
    self.stage.watched = NO;
    XCTAssertNil([self.stage.sheet valueForKey:@"pulse"]);
    self.stage.watched = YES;
    XCTAssertNotNil([self.stage.sheet valueForKey:@"pulse"]);
}

- (void)testARefusedSubscriptionIsTold {
    [self openWithSubscriptions:5 others:0 page:LWShelfPageToday];
    self.stage.example.didRefuse(@"p7 says no");
    [self.stage wait:0.1];
    LWShelfNotice *notice = [self.stage viewsOfClass:LWShelfNotice.class in:self.stage.shelf].firstObject;
    XCTAssertEqualObjects(notice.text, @"p7 says no");
    XCTAssertEqualWithAccuracy(NSMidX(notice.frame), NSMidX(self.stage.shelf.bounds), 1);
    XCTAssertGreaterThan(notice.layer.position.y, NSHeight(self.stage.shelf.bounds) / 2, @"Down is down, so it slides in from below");
    XCTAssertNil([notice hitTest:notice.frame.origin], @"It takes no clicks");
    [notice hide];
    [self.stage wait:0.3];
    XCTAssertEqual([self.stage viewsOfClass:LWShelfNotice.class in:self.stage.shelf].count, 0);
}

- (void)testLoadingIsMentionedOnlyWhereItTakesLonger {
    let example = [LWShelfExample exampleWithSubscriptions:0 others:0];
    example.supply = LWShelfSupplyLoading;
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:example dark:NO];
    self.stage.shelf.prefersNoMotion = YES;
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage wait:0.1];
    let text = NSLocalizedString(@"One moment.", nil);
    XCTAssertFalse([self.texts containsString:text]);
    [self.stage wait:0.6];
    XCTAssertTrue([self.texts containsString:text], @"%@", self.texts);
}

// MARK: - All podcasts

- (void)testTheWallShowsEverySubscriptionInSevenColumns {
    [self openWithSubscriptions:20 others:10 page:LWShelfPageAllPodcasts];
    NSArray<LWPodcastTile *> *tiles = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet];
    XCTAssertEqual(tiles.count, 20);
    XCTAssertEqualWithAccuracy(NSMinX(tiles[1].frame) - NSMinX(tiles[0].frame), 101, 0.5);
    XCTAssertEqual(NSMinY(tiles[7].frame) - NSMinY(tiles[0].frame), 136);
    XCTAssertEqual(NSMinY(tiles[6].frame), NSMinY(tiles[0].frame));
    XCTAssertEqualObjects(tiles.firstObject.podcast.name, @"Apfelfunk");
    XCTAssertTrue([self.stage.sheet.title containsString:@"20"], @"%@", self.stage.sheet.title);

    [tiles[3].hotspot accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.shelf.state.openBook.identifier, tiles[3].podcast.identifier);
}

- (void)testTheWallTellsHowManyFollowEachPodcast {
    [self openWithSubscriptions:20 others:0 page:LWShelfPageAllPodcasts];
    LWPodcastTile *tile = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet][4];
    tile.podcast.followers = 12345;
    [self.stage.example announceChange];
    let lines = [[self.stage viewsOfClass:NSTextField.class in:tile] valueForKey:@"stringValue"];
    XCTAssertTrue([lines containsObject:[LWAppLanguage textOfNumber:@12345 style:NSNumberFormatterDecimalStyle]], @"%@", lines);
    XCTAssertTrue([tile.hotspot.accessibilityHelp containsString:[LWShelfWords followersOfPodcast:tile.podcast]], @"%@", tile.hotspot.accessibilityHelp);
}

- (void)testTheWallUnsubscribesDirectly {
    [self openWithSubscriptions:20 others:0 page:LWShelfPageAllPodcasts];
    LWPodcastTile *tile = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet][4];
    let identifier = tile.podcast.identifier;
    XCTAssertEqualObjects(tile.subscribe.toolTip, NSLocalizedString(@"Unsubscribe from this podcast", nil));
    XCTAssertTrue([tile.subscribe.accessibilityLabel containsString:tile.podcast.name]);
    XCTAssertTrue(NSContainsRect(tile.cover.frame, tile.subscribe.frame));
    XCTAssertFalse(NSIntersectsRect(tile.play.frame, tile.subscribe.frame));
    XCTAssertEqual(tile.subscribe.layer.opacity, 0, @"The covers stay a wall of covers");
    [tile.hotspot pointerIsOver:YES down:NO];
    XCTAssertEqual(tile.subscribe.layer.opacity, 1);

    [tile.subscribe accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, [@"subscribe " stringByAppendingString:identifier]);
    XCTAssertFalse([[self identifiersOf:LWPodcastTile.class] containsObject:identifier]);
}

- (void)testCoversAndRowsPlayAndPauseDirectly {
    [self openWithSubscriptions:5 others:5 page:LWShelfPageNone];
    for (NSString *place in @[@"wall", @"list", @"grid", @"search"]) {
        let page = [place isEqualToString:@"wall"] ? LWShelfPageAllPodcasts : [place isEqualToString:@"search"] ? LWShelfPageSearch : LWShelfPageBrowse;
        if (self.stage.shelf.state.openPage != page) [self.stage.shelf togglePage:page];
        [self.stage wait:0.3];
        if ([place isEqualToString:@"grid"]) ((LWChoiceControl *)[self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].lastObject).choose(1);
        if (page == LWShelfPageSearch) [(LWSearchSheet *)self.stage.sheet searchFor:@"a"];

        NSUInteger audible = 0;
        for (LWPodcastCell *cell in [self.stage viewsOfClass:LWPodcastCell.class in:self.stage.sheet]) {
            let isAudible = LWShelfBroadcastIsAudible(cell.podcast.broadcast);
            XCTAssertEqual(cell.play.isHidden, !isAudible, @"%@: %@", place, cell.podcast.name);
            if (!isAudible) continue;

            audible++;
            let identifier = cell.podcast.identifier, name = cell.podcast.name;
            XCTAssertTrue(NSContainsRect(cell.cover.frame, cell.play.frame), @"%@", place);
            XCTAssertEqual(cell.play.layer.opacity, 0, @"%@", place);
            [cell.hotspot pointerIsOver:YES down:NO];
            XCTAssertEqual(cell.play.layer.opacity, 1, @"%@", place);
            // The button takes the pointer from the area below it and has to stay.
            [cell.hotspot pointerIsOver:NO down:NO];
            [cell.play pointerIsOver:YES down:NO];
            XCTAssertEqual(cell.play.layer.opacity, 1, @"%@", place);
            XCTAssertEqualObjects(cell.play.accessibilityLabel, ([NSString stringWithFormat:NSLocalizedString(@"Listen to %@ live", nil), name]));
            XCTAssertEqualObjects(cell.play.toolTip, cell.play.accessibilityLabel);

            [cell.play accessibilityPerformPress];
            XCTAssertEqualObjects(self.stage.example.listeningID, identifier, @"%@", place);
            XCTAssertEqualObjects(cell.play.accessibilityLabel, ([NSString stringWithFormat:NSLocalizedString(@"Pause %@", nil), name]));
            [cell.play accessibilityPerformPress];
            XCTAssertNil(self.stage.example.listeningID, @"%@", place);
            [cell.play pointerIsOver:NO down:NO];
            XCTAssertEqual(cell.play.layer.opacity, 0, @"%@", place);
            XCTAssertEqual(self.stage.shelf.state.openPage, page, @"Nothing was opened");
        }
        XCTAssertGreaterThan(audible, 0U, @"%@", place);
    }
}

/// Clicks into the middle of a view, without the pointer having been over it before.
- (void)clickOn:(NSView *)view {
    [self.stage clickAt:[view convertPoint:NSMakePoint(NSMidX(view.bounds), NSMidY(view.bounds)) toView:nil]];
}

/// The click that brings the window to the front comes without any motion of the pointer before it.
- (void)testAButtonNobodySeesLeavesTheClickToItsCover {
    for (NSString *name in @[@"subscribe", @"play"]) {
        [self openWithSubscriptions:5 others:0 page:LWShelfPageAllPodcasts];
        LWPodcastTile *tile = nil;
        for (LWPodcastTile *each in [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet]) if (!each.play.isHidden) tile = each;
        XCTAssertNotNil(tile);
        let identifier = tile.podcast.identifier;
        LWPillButton *button = [tile valueForKey:name];
        XCTAssertEqual(button.layer.opacity, 0, @"%@", name);
        [self clickOn:button];
        XCTAssertEqualObjects(self.stage.example.requests, @[], @"%@", name);
        XCTAssertEqualObjects(self.stage.shelf.state.openBook.identifier, identifier, @"%@", name);
        [self.stage close];
    }
}

- (void)testAButtonThatIsSeenTakesTheClick {
    [self openWithSubscriptions:5 others:0 page:LWShelfPageAllPodcasts];
    LWPodcastTile *tile = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet][1];
    let identifier = tile.podcast.identifier;
    [tile.hotspot pointerIsOver:YES down:NO];
    XCTAssertTrue([self.stage waitFor:^BOOL{ return tile.subscribe.layer.presentationLayer.opacity == 1; }]);
    [self clickOn:tile.subscribe];
    XCTAssertEqualObjects(self.stage.example.requests, @[[@"subscribe " stringByAppendingString:identifier]]);
    XCTAssertNil(self.stage.shelf.state.openBook);
}

- (void)testTheKeyboardReachesTheButtonsOnACoverAndShowsThem {
    [self openWithSubscriptions:5 others:0 page:LWShelfPageAllPodcasts];
    LWPodcastTile *tile = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet][1];
    [self.stage.window makeFirstResponder:tile.hotspot];
    [self.stage press:[NSString stringWithFormat:@"%C", (unichar)NSLeftArrowFunctionKey] modifiers:0];
    LWPodcastTile *owner = (LWPodcastTile *)((NSView *)self.stage.window.firstResponder).superview;
    XCTAssertEqual(owner.subscribe.layer.opacity, 1);
    XCTAssertEqual(tile.subscribe.layer.opacity, 0);
    [self.stage.window makeFirstResponder:owner.subscribe];
    XCTAssertEqual(owner.subscribe.layer.opacity, 1);
    [self.stage.window makeFirstResponder:nil];
    XCTAssertEqual(owner.subscribe.layer.opacity, 0);
}

/// The player takes room from the page in a small window, and no cover may be cut off at its edge.
- (void)testTheWallWrapsBesideThePlayer {
    [self openWithSubscriptions:7 others:0 page:LWShelfPageAllPodcasts];
    let player = [[NSView alloc] initWithFrame:NSZeroRect];
    NSUInteger narrow = 0;
    for (NSNumber *width in @[@1080, @1280, @1480]) for (NSNumber *beside in @[@0, @(LWShelfPlayerWidth), @520]) {
        [self.stage.window setContentSize:NSMakeSize(width.doubleValue, 900)];
        [self.stage.shelf setPlayer:beside.doubleValue ? player : nil width:beside.doubleValue];
        [self.stage wait:0.2];
        let room = NSWidth(self.stage.sheet.bounds) - 2 * LWSpineSheetMargin;
        NSArray<LWPodcastTile *> *tiles = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet];
        // In a single column the last ones are out of sight and have no tile.
        XCTAssertGreaterThan(tiles.count, 4);
        CGFloat right = 0;
        for (LWPodcastTile *tile in tiles) {
            right = MAX(right, NSMaxX([tile convertRect:tile.bounds toView:self.stage.sheet]) - LWSpineSheetMargin);
            XCTAssertEqual(NSWidth(tile.cover.frame), NSWidth(tile.bounds), @"The cover fills its cell");
            XCTAssertTrue(NSContainsRect(tile.cover.frame, tile.subscribe.frame) && NSContainsRect(tile.cover.frame, tile.play.frame));
        }
        XCTAssertEqualWithAccuracy(right, room, 0.5, @"The covers fill %@ beside %@", width, beside);
        if (room >= 7 * LWPodcastTileWidth) continue;
        narrow++;
        XCTAssertGreaterThan(NSMinY(tiles.lastObject.frame), NSMinY(tiles.firstObject.frame), @"%@ beside %@", width, beside);
    }
    XCTAssertGreaterThan(narrow, 1);
}

- (void)testAFilterFadesCoversWithoutMovingThem {
    [self openWithSubscriptions:20 others:0 page:LWShelfPageAllPodcasts];
    LWChoiceControl *filter = [self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject;
    let before = [self identifiersOf:LWPodcastTile.class];
    filter.choose(1);
    XCTAssertEqualObjects([self identifiersOf:LWPodcastTile.class], before);
    for (LWPodcastTile *tile in [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet]) {
        XCTAssertEqual(tile.isFaded, tile.podcast.broadcast != LWShelfBroadcastLive);
        XCTAssertEqual(tile.hotspot.isHidden, tile.isFaded);
        XCTAssertEqual(tile.subscribe.isHidden, tile.isFaded);
    }
}

- (void)testAWallOfThousandsKeepsOnlyWhatIsSeen {
    [self openWithSubscriptions:3000 others:0 page:LWShelfPageAllPodcasts];
    LWPodcastGrid *grid = [self.stage viewsOfClass:LWPodcastGrid.class in:self.stage.sheet].firstObject;
    let count = [self identifiersOf:LWPodcastTile.class].count;
    XCTAssertGreaterThan(count, 40);
    XCTAssertLessThan(count, 90);

    let start = CFAbsoluteTimeGetCurrent();
    let steps = 200;
    for (NSInteger i = 1; i <= steps; i++) {
        [grid.contentView scrollToPoint:NSMakePoint(0, (NSHeight(grid.documentView.frame) - NSHeight(grid.contentView.bounds)) * i / steps)];
        [grid reflectScrolledClipView:grid.contentView];
    }
    let perStep = (CFAbsoluteTimeGetCurrent() - start) / steps;
    NSLog(@"One jump over two screens: %.2f ms", perStep * 1000);
    XCTAssertLessThan(perStep, [self timeLimit:0.008], @"A whole new screen has to fit into one frame");
    XCTAssertLessThan([self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet].count, 90);
    XCTAssertTrue([[self identifiersOf:LWPodcastTile.class] containsObject:[LWShelfLists subscriptionsAmong:self.stage.example.podcasts].lastObject.identifier]);
}

- (void)testTheArrowsWalkOverTheWall {
    [self openWithSubscriptions:20 others:0 page:LWShelfPageAllPodcasts];
    NSArray<LWPodcastTile *> *tiles = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet];
    [self.stage.window makeFirstResponder:tiles[0].hotspot];
    [self.stage press:[NSString stringWithFormat:@"%C", (unichar)NSDownArrowFunctionKey] modifiers:0];
    XCTAssertEqual(self.stage.window.firstResponder, tiles[7].hotspot);
    [self.stage press:[NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey] modifiers:0];
    XCTAssertEqual(self.stage.window.firstResponder, tiles[8].hotspot);
}

- (void)testTheFocusFollowsItsPodcastWhenTheListChanges {
    [self openWithSubscriptions:20 others:0 page:LWShelfPageAllPodcasts];
    NSArray<LWPodcastTile *> *tiles = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet];
    let focused = tiles[5].podcast.identifier;
    [self.stage.window makeFirstResponder:tiles[5].hotspot];

    [self.stage.example toggleSubscription:tiles[2].podcast.identifier];
    LWPodcastTile *owner = (LWPodcastTile *)((NSView *)self.stage.window.firstResponder).superview;
    XCTAssertEqualObjects(owner.podcast.identifier, focused);
    tiles = [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet];
    XCTAssertEqual(tiles[4], owner, @"It moved up with its podcast");

    // Whoever leaves hands the focus to the one in its place.
    let next = tiles[5].podcast.identifier;
    [self.stage.example toggleSubscription:focused];
    owner = (LWPodcastTile *)((NSView *)self.stage.window.firstResponder).superview;
    XCTAssertTrue([owner isKindOfClass:LWPodcastTile.class], @"%@", owner);
    XCTAssertEqualObjects(owner.podcast.identifier, next);
}

- (void)testAKnownCoverIsThereAtOnce {
    [self openWithSubscriptions:300 others:0 page:LWShelfPageAllPodcasts];
    LWPodcastGrid *grid = [self.stage viewsOfClass:LWPodcastGrid.class in:self.stage.sheet].firstObject;
    let first = [NSSet setWithArray:[self identifiersOf:LWPodcastTile.class]];
    for (NSNumber *top in @[@5000, @0]) {
        [grid.contentView scrollToPoint:NSMakePoint(0, top.doubleValue)];
        [grid reflectScrolledClipView:grid.contentView];
        if (top.doubleValue > 0) [self.stage wait:0.3];
    }
    NSUInteger known = 0;
    for (LWPodcastTile *tile in [self.stage viewsOfClass:LWPodcastTile.class in:self.stage.sheet]) {
        let number = [tile.podcast.identifier substringFromIndex:1].integerValue;
        if (![first containsObject:tile.podcast.identifier] || number % 4 == 3) continue;
        known++;
        XCTAssertNotNil(tile.cover.picture, @"%@", tile.podcast.name);
        for (CALayer *body in tile.cover.layer.sublayers) for (CALayer *face in body.sublayers) XCTAssertEqual(face.animationKeys.count, 0, @"It dissolves again");
    }
    XCTAssertGreaterThan(known, 30);
}

- (void)testFastScrollingAsksOnlyForWhatStaysInSight {
    [self openWithSubscriptions:0 others:3000 page:LWShelfPageBrowse];
    LWPodcastGrid *grid = [self.stage viewsOfClass:LWPodcastGrid.class in:self.stage.sheet].firstObject;
    [self.stage.example.coverRequests removeAllObjects];
    for (NSInteger i = 1; i <= 120; i++) {
        [grid.contentView scrollToPoint:NSMakePoint(0, (NSHeight(grid.documentView.frame) - NSHeight(grid.contentView.bounds)) * i / 120)];
        [grid reflectScrolledClipView:grid.contentView];
        [self.stage wait:0.005];
    }
    [self.stage wait:0.4];
    let asked = self.stage.example.coverRequests;
    let seen = [NSSet setWithArray:[self identifiersOf:LWPodcastRow.class]];
    XCTAssertTrue([seen isSubsetOfSet:asked], @"What stays gets its cover");
    XCTAssertLessThanOrEqual(asked.count, seen.count + 5, @"%lu asked, %lu in sight", asked.count, seen.count);
}

// MARK: - Browse

- (void)testBrowsingShowsEveryPodcastInTheChosenOrder {
    // So few that every one of them is in sight and has a row.
    [self openWithSubscriptions:3 others:5 page:LWShelfPageBrowse];
    XCTAssertEqual([self identifiersOf:LWPodcastRow.class].count, 8);
    LWChoiceControl *order = [self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject;
    for (NSInteger i = 0; i < 3; i++) {
        order.choose(i);
        XCTAssertEqualObjects([self identifiersOf:LWPodcastRow.class],
                              [[LWShelfLists podcasts:self.stage.example.podcasts orderedBy:(LWShelfOrder)i] valueForKey:@"identifier"]);
    }
}

- (void)testSubscribingWhilstBrowsingLeavesTheRowInPlace {
    [self openWithSubscriptions:3 others:9 page:LWShelfPageBrowse];
    let before = [self identifiersOf:LWPodcastRow.class];
    LWPodcastRow *row = nil;
    for (LWPodcastRow *next in [self.stage viewsOfClass:LWPodcastRow.class in:self.stage.sheet]) if (!next.podcast.isSubscribed) row = next;
    let identifier = row.podcast.identifier;
    [row.subscribe accessibilityPerformPress];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, [@"subscribe " stringByAppendingString:identifier]);
    XCTAssertTrue(row.subscribe.isChosen);
    XCTAssertEqualObjects([self identifiersOf:LWPodcastRow.class], before);
    XCTAssertTrue([[self.stage.shelf.state.books valueForKey:@"identifier"] containsObject:identifier]);
}

- (void)testTheSearchInvitesToSubscribe {
    [self openWithSubscriptions:3 others:9 page:LWShelfPageSearch];
    [(LWSearchSheet *)self.stage.sheet searchFor:@"podcast"];
    LWPodcastRow *row = [self.stage viewsOfClass:LWPodcastRow.class in:self.stage.sheet].firstObject;
    XCTAssertNotNil(row.subscribe.fillColor, @"The dark button is what one is meant to press");
    [row.subscribe accessibilityPerformPress];
    XCTAssertTrue(row.podcast.isSubscribed);
    XCTAssertNil(row.subscribe.fillColor);
    XCTAssertFalse(row.subscribe.isChosen);
}

- (void)testTheRowsStayInPlaceAfterAReconnect {
    [self openWithSubscriptions:3 others:9 page:LWShelfPageBrowse];
    let before = [self identifiersOf:LWPodcastRow.class];
    self.stage.example.supply = LWShelfSupplyOffline;
    [self.stage.example announceChange];
    self.stage.example.supply = LWShelfSupplyReady;
    let latest = self.stage.example.podcasts.lastObject;
    latest.lastActivity = NSDate.date;
    [self.stage.example announceChange];
    XCTAssertEqualObjects([self identifiersOf:LWPodcastRow.class], before);

    // Opening the page anew sorts anew.
    [self.stage.shelf togglePage:LWShelfPageToday];
    [self.stage wait:0.3];
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage wait:0.3];
    XCTAssertNotEqualObjects([self identifiersOf:LWPodcastRow.class], before);
}

// MARK: - Search

- (void)testTypingAnywhereSearches {
    [self openWithSubscriptions:8 others:8 page:LWShelfPageNone];
    [self.stage press:@"w" modifiers:0];
    [self.stage press:@"r" modifiers:0];
    [self.stage wait:0.6];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageSearch);
    LWSearchSheet *sheet = self.stage.sheet;
    XCTAssertEqualObjects(sheet.field.stringValue, @"wr");
    XCTAssertEqualObjects([[self.stage viewsOfClass:LWPodcastRow.class in:sheet] valueForKeyPath:@"podcast.name"], @[@"Wrint"]);

    [self.stage press:@"i" modifiers:0];
    XCTAssertEqualObjects(sheet.field.stringValue, @"wri", @"The keyboard writes on where typing began");
    [self.stage press:@"\r" modifiers:0];
    XCTAssertEqualObjects(self.stage.shelf.state.openBook.name, @"Wrint");
}

- (void)testTheSearchIsClearedWithAButton {
    [self openWithSubscriptions:3 others:3 page:LWShelfPageSearch];
    LWSearchSheet *sheet = self.stage.sheet;
    // A hidden button is part of the test, and the stage only finds what is seen.
    NSButton *button = [sheet.subviews filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSView *view, NSDictionary *bindings) { return [view isKindOfClass:NSButton.class]; }]].firstObject;
    XCTAssertEqualObjects(button.accessibilityLabel, NSLocalizedString(@"Clear search", nil));
    XCTAssertTrue(button.isHidden, @"There is nothing to clear");

    [self.stage press:@"p" modifiers:0];
    XCTAssertEqualObjects(sheet.field.stringValue, @"p");
    XCTAssertFalse(button.isHidden);
    XCTAssertTrue(NSContainsRect(sheet.bounds, button.frame));
    XCTAssertLessThanOrEqual(NSMaxX(sheet.field.frame), NSMinX(button.frame), @"No letter runs below it");

    [button performClick:nil];
    XCTAssertEqualObjects(sheet.field.stringValue, @"");
    XCTAssertTrue(button.isHidden);
    XCTAssertEqual([self.stage viewsOfClass:LWPodcastTile.class in:sheet].count, 0);
    [self.stage press:@"w" modifiers:0];
    XCTAssertEqualObjects(sheet.field.stringValue, @"w", @"The caret stayed in the field");
}

- (void)testSubscribingAndFilteringAreExplainedBelowTheRestingPointer {
    [self openWithSubscriptions:3 others:3 page:LWShelfPageBrowse];
    for (LWPodcastRow *row in [self.stage viewsOfClass:LWPodcastRow.class in:self.stage.sheet]) {
        let action = row.podcast.isSubscribed ? NSLocalizedString(@"Unsubscribe from this podcast", nil) : NSLocalizedString(@"Subscribe to this podcast", nil);
        XCTAssertEqualObjects(row.subscribe.toolTip, action);
    }
    for (NSNumber *page in @[@(LWShelfPageBrowse), @(LWShelfPageAllPodcasts)]) {
        if (self.stage.shelf.state.openPage != page.integerValue) [self.stage.shelf togglePage:page.integerValue];
        [self.stage wait:0.3];
        for (LWChoiceControl *choice in [self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet]) {
            for (NSView *pill in choice.subviews) XCTAssertGreaterThan(pill.toolTip.length, 0, @"%@", pill.accessibilityLabel);
        }
    }
}

- (void)testSpaceAndShortcutsDoNotSearch {
    [self openWithSubscriptions:3 others:0 page:LWShelfPageNone];
    [self.stage press:@"x" modifiers:NSEventModifierFlagControl];
    [self.stage press:[NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey] modifiers:0];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone);
}

- (void)testWhatIsTypedBesideTheFieldArrivesInIt {
    [self openWithSubscriptions:3 others:0 page:LWShelfPageSearch];
    LWSearchSheet *sheet = self.stage.sheet;
    [sheet searchFor:@"podcast"];
    for (NSString *key in @[@"&", @"-", @"4"]) {
        [self.stage.window makeFirstResponder:self.stage.shelf];
        [self.stage press:key modifiers:0];
    }
    XCTAssertEqualObjects(sheet.field.stringValue, @"podcast&-4");
    // Space belongs to the player everywhere outside of a text.
    [self.stage.window makeFirstResponder:self.stage.shelf];
    for (NSString *key in @[@" ", @"\t", [NSString stringWithFormat:@"%C", (unichar)NSUpArrowFunctionKey]]) [self.stage.shelf keyDown:[self keyEvent:key]];
    XCTAssertEqualObjects(sheet.field.stringValue, @"podcast&-4");
}

- (NSEvent *)keyEvent:(NSString *)key {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:self.stage.window.windowNumber
                             context:nil characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:0];
}

/// Without a motion the search is there at once and the next letter meets its field, otherwise it still glides open.
- (void)testASpaceWhilstTheSearchOpensIsKept {
    for (NSNumber *prefersNoMotion in @[@YES, @NO]) {
        [self.stage close];
        [self openWithSubscriptions:3 others:0 page:LWShelfPageNone];
        self.stage.shelf.prefersNoMotion = prefersNoMotion.boolValue;
        for (NSString *key in @[@"a", @" ", @"b"]) [self.stage.window.firstResponder keyDown:[self keyEvent:key]];
        [self.stage wait:1];
        XCTAssertEqualObjects(((LWSearchSheet *)self.stage.sheet).field.stringValue, @"a b", @"Without motion: %@", prefersNoMotion);
    }
}

- (void)testHitsThatVanishLeaveAWord {
    [self openWithSubscriptions:10 others:10 page:LWShelfPageSearch];
    LWSearchSheet *sheet = self.stage.sheet;
    [sheet searchFor:@"miriam"];
    let podcasts = self.stage.example.podcasts;
    self.stage.example.supply = LWShelfSupplyOffline;
    [self.stage.example announceChange];
    XCTAssertEqual([self identifiersOf:LWPodcastTile.class].count, 2);
    XCTAssertTrue([self.texts containsString:NSLocalizedString(@"You are offline.", nil)], @"%@", self.texts);

    self.stage.example.supply = LWShelfSupplyReady;
    self.stage.example.podcasts = [podcasts filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"creator != 'Miriam Feld'"]];
    [self.stage.example announceChange];
    XCTAssertTrue([self.texts containsString:NSLocalizedString(@"Nothing found", nil)], @"%@", self.texts);
    XCTAssertEqual([self identifiersOf:LWPodcastTile.class].count, 0);

    self.stage.example.podcasts = podcasts;
    [self.stage.example announceChange];
    XCTAssertEqual([self identifiersOf:LWPodcastTile.class].count, 2, @"They return with their podcasts");
}

- (void)testTheTypedLettersAreMarkedInNames {
    [self openWithSubscriptions:10 others:10 page:LWShelfPageSearch];
    LWSearchSheet *sheet = self.stage.sheet;
    [sheet searchFor:@" KOH "];
    let pill = [self pillWithTitle:@"Jörg Köhler"];
    XCTAssertTrue(NSEqualRanges(pill.markedRange, NSMakeRange(5, 3)), @"%@", NSStringFromRange(pill.markedRange));

    [sheet searchFor:@"eintracht pod"];
    XCTAssertEqualObjects(self.markedLetters, @[@"Eintracht Pod"]);
    [sheet searchFor:@"podcast eintracht"];
    XCTAssertEqualObjects(self.markedLetters, @[@"Podcast"], @"In another order the first word");
    [sheet searchFor:@"audio"];
    XCTAssertEqualObjects(self.markedLetters, @[@"Audio"]);
    [sheet searchFor:@""];
    XCTAssertEqualObjects(self.markedLetters, @[]);
}

/// The marked letters of every name that is seen.
- (NSArray<NSString *> *)markedLetters {
    let letters = [NSMutableArray<NSString *> new];
    for (LWMarkedLabel *label in [self.stage viewsOfClass:LWMarkedLabel.class in:self.stage.sheet]) {
        if (!label.isHiddenOrHasHiddenAncestor && label.markedRange.length) [letters addObject:[label.stringValue substringWithRange:label.markedRange]];
    }
    return letters;
}

- (void)testFiltersAndOrdersAreUnderlinedWords {
    [self openWithSubscriptions:20 others:5 page:LWShelfPageAllPodcasts];
    XCTAssertTrue(((LWChoiceControl *)[self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject).isUnderlined);
    [self.stage.shelf togglePage:LWShelfPageBrowse];
    [self.stage wait:0.3];
    XCTAssertTrue(((LWChoiceControl *)[self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject).isUnderlined);
}

- (void)testTheSearchFindsCreatorsAndSeparatesWhatIsFollowed {
    [self openWithSubscriptions:10 others:10 page:LWShelfPageSearch];
    LWSearchSheet *sheet = self.stage.sheet;
    [sheet searchFor:@"miriam"];
    XCTAssertEqual([self identifiersOf:LWPodcastTile.class].count, 2);
    XCTAssertEqual([self identifiersOf:LWPodcastRow.class].count, 2);
    LWPodcastRow *row = [self.stage viewsOfClass:LWPodcastRow.class in:sheet].firstObject;
    [row.subscribe accessibilityPerformPress];
    XCTAssertEqual([self identifiersOf:LWPodcastRow.class].count, 2, @"Nothing leaves from under the pointer");

    [sheet searchFor:@"xqxqxq"];
    XCTAssertTrue([self.texts containsString:@"xqxqxq"], @"%@", self.texts);
}

- (void)testASearchFromOutsideLeavesTheCaretBehindTheText {
    [self openWithSubscriptions:3 others:0 page:LWShelfPageSearch];
    LWSearchSheet *sheet = self.stage.sheet;
    [sheet focusField];
    [sheet searchFor:@"miriam"];
    XCTAssertTrue(NSEqualRanges(sheet.field.currentEditor.selectedRange, NSMakeRange(6, 0)));
}

- (void)testAPastedBookIsCutToWhatIsSearched {
    [self openWithSubscriptions:3 others:0 page:LWShelfPageSearch];
    LWSearchSheet *sheet = self.stage.sheet;
    let book = [@"" stringByPaddingToLength:100000 withString:@"podcast 2 " startingAtIndex:0];
    sheet.field.stringValue = book;
    [NSNotificationCenter.defaultCenter postNotificationName:NSControlTextDidChangeNotification object:sheet.field];
    XCTAssertEqual(sheet.field.stringValue.length, LWShelfSearchLimit);

    [self.stage.window makeFirstResponder:self.stage.shelf];
    self.stage.shelf.search(book);
    XCTAssertEqual(sheet.field.stringValue.length, LWShelfSearchLimit);
}

- (void)testMoreHitsAreShownOnRequest {
    [self openWithSubscriptions:30 others:30 page:LWShelfPageSearch];
    [self.stage.sheet searchFor:@"podcast"];
    XCTAssertEqual([self identifiersOf:LWPodcastTile.class].count, 6);
    XCTAssertEqual([self identifiersOf:LWPodcastRow.class].count, 3);
    [[self pillWithTitle:NSLocalizedString(@"Show more", nil)] accessibilityPerformPress];
    XCTAssertGreaterThan([self identifiersOf:LWPodcastTile.class].count, 6);
    XCTAssertEqual([self identifiersOf:LWPodcastRow.class].count, 3);
}

- (void)testASearchOverThousandsAnswersInTime {
    [self openWithSubscriptions:30 others:2970 page:LWShelfPageSearch];
    let start = CFAbsoluteTimeGetCurrent();
    [self.stage.sheet searchFor:@"podcast 2"];
    let duration = CFAbsoluteTimeGetCurrent() - start;
    NSLog(@"A search over 3000 podcasts: %.1f ms", duration * 1000);
    XCTAssertLessThan(duration, [self timeLimit:0.1]);
}

// MARK: - First start

- (void)testAListenerWithoutPodcastsGetsSuggestions {
    [self openWithSubscriptions:0 others:30 page:LWShelfPageNone];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageToday);
    XCTAssertEqual(self.stage.shelf.state.books.count, 14);
    XCTAssertEqualObjects(self.stage.sheet.title, NSLocalizedString(@"What do you enjoy?", nil));
    XCTAssertEqual([self identifiersOf:LWLiveCard.class].count, 2);

    let spine = [self.stage spineOf:self.stage.shelf.state.books.firstObject.identifier];
    XCTAssertTrue(spine.isSuggestion);
    XCTAssertEqual(spine.spine.accessibilityCustomActions.count, 0U, @"A suggestion has no place of its own");
    XCTAssertFalse(spine.listen.isHidden);
    [spine.listen accessibilityPerformPress];
    [self.stage wait:0.4];
    XCTAssertEqualObjects(self.stage.example.requests.lastObject, [@"subscribe " stringByAppendingString:spine.podcast.identifier]);
    XCTAssertFalse(spine.isSuggestion);
    XCTAssertEqual(self.stage.shelf.state.books.count, 14);

    let done = [self pillWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Done, %ld in the shelf", nil), 1L]];
    XCTAssertNotNil(done);
    [done accessibilityPerformPress];
    [self.stage wait:0.4];
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone);
    XCTAssertEqual(self.stage.shelf.state.books.count, 1);
}

- (void)testTheFirstStartEndsWhenAnAccountBringsSubscriptions {
    [self openWithSubscriptions:0 others:40 page:LWShelfPageNone];
    XCTAssertEqual(self.stage.shelf.state.suggestions.count, 14);
    // One of them was chosen by hand before. It is not the account.
    [self.stage.example toggleSubscription:@"p1"];
    XCTAssertNotNil(self.stage.shelf.state.suggestions);

    for (LWShelfPodcast *podcast in [self.stage.example.podcasts subarrayWithRange:NSMakeRange(10, 26)]) podcast.subscribed = YES;
    [self.stage.example announceChange];
    [self.stage wait:0.4];
    XCTAssertNil(self.stage.shelf.state.suggestions);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageNone, @"The sheet of the first start closes with it");
    for (LWShelfPodcast *book in self.stage.shelf.state.books) XCTAssertTrue(book.isSubscribed);
}

- (void)testAnAccountEndsTheFirstStartBehindTheSettings {
    [self openWithSubscriptions:0 others:40 page:LWShelfPageNone];
    [self.stage.shelf togglePage:LWShelfPageSettings];
    self.stage.example.podcasts[20].subscribed = YES;
    [self.stage.example announceChange];
    XCTAssertNil(self.stage.shelf.state.suggestions);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageSettings, @"Whoever just signed in stays where they are");
}

- (void)testSigningInPreparesTheAccount {
    [self openWithSubscriptions:0 others:20 page:LWShelfPageNone];
    __block NSUInteger prepared = 0;
    self.stage.shelf.willSignIn = ^{ prepared++; };
    [[self pillWithTitle:NSLocalizedString(@"Sign In", nil)] accessibilityPerformPress];
    XCTAssertEqual(prepared, 1);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageSettings);
}

- (void)testTheFirstStartImportsInTheSettings {
    [self openWithSubscriptions:0 others:20 page:LWShelfPageNone];
    __block NSUInteger prepared = 0;
    self.stage.shelf.willImport = ^{ prepared++; };
    [[self pillWithTitle:NSLocalizedString(@"Import Subscriptions", nil)] accessibilityPerformPress];
    XCTAssertEqual(prepared, 1);
    XCTAssertEqual(self.stage.shelf.state.openPage, LWShelfPageSettings);
}

- (void)testTheTitleOfTheFirstStartFitsInEveryLanguage {
    for (NSString *language in @[@"de", @"en"]) {
        let bundle = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:language ofType:@"lproj"]];
        let title = [NSTextField shelfHeadlineWithText:[bundle localizedStringForKey:@"What do you enjoy?" value:nil table:nil]];
        XCTAssertLessThanOrEqual(NSMaxX(title.frame), 482 - LWSpineSheetMargin + 4, @"%@", title.stringValue);
    }
}

- (void)testTheCoverOfASuggestionLosesHalfItsColor {
    CGFloat (^saturation)(id) = ^(id image) {
        return [[[[NSBitmapImageRep alloc] initWithCGImage:(__bridge CGImageRef)image] colorAtX:1 y:1] saturationComponent];
    };
    let map = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:4 pixelsHigh:4 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    for (NSInteger i = 0; i < 16; i++) [map setColor:[NSColor colorWithDeviceRed:0.9 green:0.2 blue:0.2 alpha:1] atX:i % 4 y:i / 4];
    id cover = (__bridge id)map.CGImage;
    let before = saturation(cover), after = saturation([LWShelfPictures paleCover:cover]);
    XCTAssertGreaterThan(after, before * 0.25);
    XCTAssertLessThan(after, before * 0.75);
}

- (void)testSuggestionsWaitForTheServer {
    let example = [LWShelfExample exampleWithSubscriptions:0 others:0];
    example.supply = LWShelfSupplyUnreachable;
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1080, 680) example:example dark:NO];
    XCTAssertNil(self.stage.shelf.state.suggestions);
    example.podcasts = [LWShelfExample exampleWithSubscriptions:0 others:5].podcasts;
    example.supply = LWShelfSupplyReady;
    [example announceChange];
    XCTAssertEqual(self.stage.shelf.state.suggestions.count, 5);
}

- (void)testAClosedShelfIsForgotten {
    __weak LWShelfView *shelf;
    @autoreleasepool {
        [self openWithSubscriptions:3 others:3 page:LWShelfPageBrowse];
        shelf = self.stage.shelf;
        [self.stage close];
        self.stage = nil;
    }
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
    XCTAssertNil(shelf);
}

// MARK: - Pictures

- (void)testKeepPictures {
    if (!NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"]) return;

    NSDictionary<NSString *, NSValue *> *sizes = @{@"1080": @(NSMakeSize(1080, 680)), @"1480": @(NSMakeSize(1480, 900)), @"2200": @(NSMakeSize(2200, 1300))};
    NSArray<NSString *> *names = @[@"", @"heute", @"", @"alle", @"stoebern", @"suche"];
    for (NSString *width in sizes) for (NSNumber *dark in @[@NO, @YES]) {
        NSString *end = [NSString stringWithFormat:@"-%@%@", width, dark.boolValue ? @"-dunkel" : @""];
        let example = [LWShelfExample exampleWithSubscriptions:37 others:60];
        example.obeys = YES;
        self.stage = [[LWShelfStage alloc] initWithSize:sizes[width].sizeValue example:example dark:dark.boolValue];
        for (NSNumber *page in @[@(LWShelfPageToday), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse), @(LWShelfPageSearch)]) {
            [self.stage.shelf togglePage:page.integerValue];
            [self.stage wait:1.2];
            if (page.integerValue == LWShelfPageSearch) {
                [self.stage keep:[@"suche-leer" stringByAppendingString:end]];
                [self.stage.sheet searchFor:@"mi"];
                [self.stage wait:0.4];
            }
            [self.stage keep:[names[page.unsignedIntegerValue] stringByAppendingString:end]];
            if (page.integerValue == LWShelfPageAllPodcasts) {
                ((LWChoiceControl *)[self.stage viewsOfClass:LWChoiceControl.class in:self.stage.sheet].firstObject).choose(1);
                [self.stage wait:0.5];
                [self.stage keep:[@"alle-live" stringByAppendingString:end]];
            }
        }
        example.didRefuse([NSString stringWithFormat:NSLocalizedString(@"“%@” could not be subscribed to.", nil), @"Freak Show"]);
        [self.stage wait:0.6];
        [self.stage keep:[@"suche-meldung" stringByAppendingString:end]];
        for (NSNumber *supply in @[@(LWShelfSupplyOffline), @(LWShelfSupplyUnreachable)]) {
            example.supply = supply.integerValue;
            [example announceChange];
            for (NSNumber *page in @[@(LWShelfPageToday), @(LWShelfPageBrowse)]) {
                [self.stage.shelf togglePage:page.integerValue];
                [self.stage wait:1.2];
                [self.stage keep:[NSString stringWithFormat:@"%@-%@%@", names[page.unsignedIntegerValue], supply.integerValue == LWShelfSupplyOffline ? @"offline" : @"server", end]];
            }
        }
        [self.stage close];

        self.stage = [[LWShelfStage alloc] initWithSize:sizes[width].sizeValue example:[LWShelfExample exampleWithSubscriptions:0 others:40] dark:dark.boolValue];
        self.stage.example.obeys = YES;
        [self.stage wait:1];
        [self.stage keep:[@"erster-start" stringByAppendingString:end]];
        [self.stage.example toggleSubscription:self.stage.shelf.state.books[2].identifier];
        [self.stage wait:1];
        [self.stage keep:[@"erster-start-abo" stringByAppendingString:end]];
        [self.stage close];

        let empty = [LWShelfExample exampleWithSubscriptions:0 others:0];
        empty.supply = LWShelfSupplyUnreachable;
        self.stage = [[LWShelfStage alloc] initWithSize:sizes[width].sizeValue example:empty dark:dark.boolValue];
        for (NSNumber *page in @[@(LWShelfPageAllPodcasts), @(LWShelfPageBrowse), @(LWShelfPageSearch)]) {
            [self.stage.shelf togglePage:page.integerValue];
            [self.stage wait:1.2];
            [self.stage keep:[NSString stringWithFormat:@"%@-nichts%@", names[page.unsignedIntegerValue], end]];
        }
        [self.stage close];
    }
}

@end
