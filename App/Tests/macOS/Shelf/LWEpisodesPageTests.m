//
//  LWEpisodesPageTests.m
//  The episodes of a podcast as a list: words, rows, filters, years and the keyboard.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWAppLanguage.h"
#import "LWChoiceControl.h"
#import "LWEpisodeList.h"
#import "LWEpisodeWords.h"
#import "LWEpisodesPage.h"
#import "LWShelfExample.h"
#import "Macros.h"

@interface LWEpisodesPageTests : XCTestCase
@property (nonatomic, strong) LWEpisodesPage *page;
@property (nonatomic, strong) NSWindow *window;
@end

@implementation LWEpisodesPageTests

- (void)setUp {
    [self speak:@"de"];
    self.page = [[LWEpisodesPage alloc] initWithName:@"Freak Show"];
    // The window is never ordered in.
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 516, 400) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:YES];
    self.window.releasedWhenClosed = NO;
    self.page.frame = NSMakeRect(0, 0, 516, 400);
    [self.window.contentView addSubview:self.page];
}

- (void)tearDown {
    [self.window close];
    [self speak:@"en"];
}

- (void)speak:(NSString *)language { [LWAppLanguage useLanguages:@[language] inBundle:NSBundle.mainBundle]; }

- (NSArray<LWEpisode *> *)episodes:(NSUInteger)count {
    let example = [LWShelfExample exampleWithSubscriptions:1];
    [example addEpisodes:count toPodcast:@"p0"];
    return example.episodes[@"p0"];
}

- (NSArray<__kindof NSView *> *)viewsOf:(Class)kind in:(NSView *)view {
    let found = [NSMutableArray<NSView *> new];
    for (NSView *child in view.subviews) {
        if (child.isHidden) continue;
        if ([child isKindOfClass:kind]) [found addObject:child];
        [found addObjectsFromArray:[self viewsOf:kind in:child]];
    }
    return found;
}

- (LWEpisodeList *)list { return [self viewsOf:LWEpisodeList.class in:self.page].firstObject; }
- (NSArray<LWEpisodeRow *> *)rows { return [self viewsOf:LWEpisodeRow.class in:self.list]; }
- (NSString *)texts { return [[[self viewsOf:NSTextField.class in:self.page] valueForKey:@"stringValue"] componentsJoinedByString:@"|"]; }

- (NSArray<NSView *> *)years {
    return [[self viewsOf:NSClassFromString(@"LWEpisodeYear") in:self.page] sortedArrayUsingComparator:^(NSView *one, NSView *other) { return [@(NSMinY(one.frame)) compare:@(NSMinY(other.frame))]; }];
}

- (NSString *)currentYear {
    for (NSView *year in self.years) if ([[year valueForKey:@"current"] boolValue]) return year.accessibilityLabel;
    return nil;
}

// MARK: - Words

- (LWEpisode *)episodeAt:(NSString *)day position:(NSTimeInterval)position {
    let episode = LWEpisode.new;
    let calendar = NSCalendar.currentCalendar;
    let parts = [day componentsSeparatedByString:@"-"];
    let date = NSDateComponents.new;
    date.year = parts[0].integerValue ?: [calendar component:NSCalendarUnitYear fromDate:NSDate.date];
    date.month = parts[1].integerValue;
    date.day = parts[2].integerValue;
    date.hour = 12;
    episode.title = @"Zuhause laden";
    episode.summary = @"Jana erklärt es.";
    episode.date = [calendar dateFromComponents:date];
    episode.duration = 5280;
    episode.position = position;
    return episode;
}

- (void)testAnEpisodeIsDescribedInBothLanguages {
    let fresh = [self episodeAt:@"0-12-3" position:0], old = [self episodeAt:@"2019-12-3" position:2040];
    XCTAssertEqualObjects([LWEpisodeWords lineOfEpisode:fresh], @"Jana erklärt es, 3. Dez.");
    XCTAssertEqualObjects([LWEpisodeWords timeOfEpisode:fresh], @"1 Std. 28 Min.");
    XCTAssertEqualObjects([LWEpisodeWords timeOfEpisode:old], @"noch 54 Min.");
    XCTAssertEqualObjects([LWEpisodeWords factsOfEpisode:old], @"3. Dez. 2019, noch 54 Min.");
    XCTAssertEqualObjects([LWEpisodeWords labelOfEpisode:fresh], @"Zuhause laden, 3. Dezember, 1 Stunde und 28 Minuten, Nicht gehört");
    [self speak:@"en"];
    // The order of day and month belongs to the region of the Mac.
    let line = [LWEpisodeWords lineOfEpisode:fresh], facts = [LWEpisodeWords factsOfEpisode:old];
    XCTAssertTrue([line containsString:@"Dec"] && ![line containsString:@"Dez"], @"%@", line);
    XCTAssertTrue([facts containsString:@"Dec"] && [facts hasSuffix:@"2019, 54 min left"], @"%@", facts);
    fresh.heard = YES;
    XCTAssertTrue([[LWEpisodeWords labelOfEpisode:fresh] hasSuffix:@", Heard"], @"%@", [LWEpisodeWords labelOfEpisode:fresh]);
}

- (void)testWhatNobodyKnowsIsLeftOut {
    let episode = LWEpisode.new;
    episode.title = @"Ohne alles";
    XCTAssertEqualObjects([LWEpisodeWords lineOfEpisode:episode], @"");
    XCTAssertEqualObjects([LWEpisodeWords timeOfEpisode:episode], @"");
    XCTAssertEqualObjects([LWEpisodeWords labelOfEpisode:episode], @"Ohne alles, Nicht gehört");
}

// MARK: - Rows

- (void)testAThousandEpisodesNeedOnlyTheRowsInSight {
    self.page.episodes = [self episodes:1000];
    XCTAssertEqual(self.page.shownEpisodes.count, 1000U);
    XCTAssertLessThan(self.rows.count, 12U);
    let before = [NSSet setWithArray:self.rows];
    [self.list showFrom:30000];
    XCTAssertLessThan(self.rows.count, 12U);
    XCTAssertTrue([before intersectsSet:[NSSet setWithArray:self.rows]], @"Rows are used again");
    XCTAssertEqual(self.list.topIndex, (NSUInteger)(30000 / LWEpisodeRowHeight));
}

- (void)testAClickChoosesAndTheReturnKeyPlays {
    self.page.episodes = [self episodes:5];
    let calls = [NSMutableArray<NSString *> new];
    self.page.choose = ^(LWEpisode *episode, BOOL isStep) { [calls addObject:[NSString stringWithFormat:@"choose %lld %d", episode.number, isStep]]; };
    self.page.play = ^(LWEpisode *episode) { [calls addObject:[NSString stringWithFormat:@"play %lld", episode.number]]; };
    LWEpisodeRow *row = [self.list cellAtIndex:1];
    [row accessibilityPerformPress];
    XCTAssertTrue([row.accessibilityCustomActions.firstObject.name isEqualToString:@"Hören"]);
    XCTAssertTrue(row.accessibilityCustomActions.firstObject.handler());
    XCTAssertEqualObjects(calls, (@[@"choose 4 0", @"play 4"]));
}

- (void)testVoiceOverHearsWhatIsChosenAndWhatPlays {
    self.page.episodes = [self episodes:5];
    self.page.chosen = 4;
    self.page.playing = 3;
    LWEpisodeRow *chosen = [self.list cellAtIndex:1], *playing = [self.list cellAtIndex:2];
    XCTAssertTrue(chosen.isAccessibilitySelected);
    XCTAssertFalse(playing.isAccessibilitySelected);
    XCTAssertEqualObjects(playing.accessibilityValueDescription, @"Läuft gerade");
    XCTAssertEqualObjects(playing.accessibilityCustomActions.firstObject.name, @"Pause");
    XCTAssertEqualObjects(self.list.accessibilityLabel, @"Folgen von Freak Show");
}

- (void)testListeningChangesOnlyItsRow {
    self.page.episodes = [self episodes:20];
    let rows = self.rows;
    let heard = LWEpisode.new;
    heard.number = 20;
    heard.position = 600;
    heard.duration = 3600;
    [self.page noteListeningTo:heard];
    LWEpisodeRow *row = [self.list cellAtIndex:0];
    XCTAssertEqual(row.episode.position, 600);
    XCTAssertTrue([row.accessibilityLabel containsString:@"noch 50 Min."], @"%@", row.accessibilityLabel);
    XCTAssertEqualObjects(self.rows, rows);
}

// MARK: - Filters

- (void)testTheFiltersShowUnheardAndStartedEpisodes {
    self.page.episodes = [self episodes:15];
    XCTAssertEqual(self.page.shownEpisodes.count, 15U);
    self.page.filter = 1;
    for (LWEpisode *episode in self.page.shownEpisodes) XCTAssertFalse(episode.isHeard);
    XCTAssertEqual(self.page.shownEpisodes.count, 12U);
    self.page.filter = 2;
    XCTAssertEqualObjects([self.page.shownEpisodes valueForKey:@"number"], @[@14]);
}

- (void)testEveryFilterIsExplainedBelowTheRestingPointer {
    LWChoiceControl *filters = [self viewsOf:LWChoiceControl.class in:self.page].firstObject;
    XCTAssertEqual(filters.subviews.count, 3U);
    for (NSView *pill in filters.subviews) XCTAssertGreaterThan(pill.toolTip.length, 0U, @"%@", pill.accessibilityLabel);
}

- (void)testAnEpisodeStaysUntilSomebodyFiltersAgain {
    self.page.episodes = [self episodes:15];
    self.page.filter = 1;
    let heard = LWEpisode.new;
    heard.number = 15;
    heard.heard = YES;
    [self.page noteListeningTo:heard];
    self.page.episodes = self.page.episodes;
    XCTAssertEqual(self.page.shownEpisodes.count, 12U);
    self.page.filter = 1;
    XCTAssertEqual(self.page.shownEpisodes.count, 11U);
}

- (void)testAnEmptyListSaysWhy {
    XCTAssertEqualObjects(self.texts, @"", @"Nothing is known yet");
    self.page.episodes = @[];
    XCTAssertTrue([self.texts containsString:@"Noch gibt es keine Folgen."], @"%@", self.texts);
    let heard = [self episodes:1];
    heard.firstObject.heard = YES;
    self.page.episodes = heard;
    XCTAssertEqualObjects(self.texts, @"");
    self.page.filter = 1;
    XCTAssertEqualObjects(self.texts, @"Du hast alles gehört.");
    self.page.filter = 2;
    XCTAssertEqualObjects(self.texts, @"Du hast keine Folge angefangen.");
    [self speak:@"en"];
    [self.page translate];
    XCTAssertEqualObjects(self.texts, @"You haven't started any episode.");
}

- (void)testABrokenFeedTellsHowOldTheEpisodesAre {
    self.page.episodes = [self episodes:3];
    let top = NSMinY(self.list.frame);
    self.page.staleSince = [self episodeAt:@"0-12-3" position:0].date;
    XCTAssertEqualObjects(self.texts, @"Zuletzt aktualisiert am 3. Dezember");
    XCTAssertGreaterThan(NSMinY(self.list.frame), top);
    self.page.staleSince = nil;
    XCTAssertEqual(NSMinY(self.list.frame), top);
}

// MARK: - Years

- (void)testTheYearsLeadThroughTheList {
    self.page.episodes = [self episodes:300];
    NSArray<NSString *> *years = [self.years valueForKey:@"accessibilityLabel"];
    XCTAssertGreaterThan(years.count, 4U);
    XCTAssertEqualObjects(years.firstObject, self.currentYear);
    [self.years[3] accessibilityPerformPress];
    XCTAssertEqualObjects(self.currentYear, years[3]);
    let first = self.page.shownEpisodes[self.list.topIndex];
    XCTAssertEqual([NSCalendar.currentCalendar component:NSCalendarUnitYear fromDate:first.date], [years[3] integerValue]);
}

- (void)testManyYearsAreThinnedOutAndASingleOneIsNotShown {
    let episodes = [NSMutableArray<LWEpisode *> new];
    for (NSInteger year = 2026; year > 1986; year--) {
        let episode = [self episodeAt:[NSString stringWithFormat:@"%ld-5-1", year] position:0];
        episode.number = year;
        [episodes addObject:episode];
    }
    self.page.episodes = episodes;
    XCTAssertLessThan(self.years.count, 14U);
    XCTAssertEqualObjects(self.years.firstObject.accessibilityLabel, @"2026");
    XCTAssertEqualObjects(self.years.lastObject.accessibilityLabel, @"1987");
    XCTAssertLessThanOrEqual(NSMaxY(self.years.lastObject.frame), 400);
    self.page.episodes = [episodes subarrayWithRange:NSMakeRange(0, 1)];
    XCTAssertEqual(self.years.count, 0U);
}

// MARK: - Keyboard

- (void)testTheArrowsGoFromOneEpisodeToTheNext {
    self.page.episodes = [self episodes:50];
    let steps = [NSMutableArray<NSNumber *> new];
    __weak let page = self.page;
    self.page.choose = ^(LWEpisode *episode, BOOL isStep) {
        XCTAssertTrue(isStep);
        [steps addObject:@(episode.number)];
        page.chosen = episode.number;
    };
    [self.page stepBy:1];
    [self.page stepBy:1];
    [self.page stepBy:-1];
    [self.page stepBy:-1];
    XCTAssertEqualObjects(steps, (@[@50, @49, @50]));
    for (NSUInteger i = 0; i < 20; i++) [self.page stepBy:1];
    let row = (LWEpisodeRow *)self.window.firstResponder;
    XCTAssertTrue([row isKindOfClass:LWEpisodeRow.class]);
    XCTAssertEqual(row.episode.number, 30);
    XCTAssertTrue(NSContainsRect(self.list.contentView.bounds, [self.list frameOf:20]));
}

- (void)testTheReturnKeyPlaysTheChosenEpisode {
    self.page.episodes = [self episodes:5];
    __block int64_t played = 0;
    self.page.play = ^(LWEpisode *episode) { played = episode.number; };
    XCTAssertFalse([self.page playChosen]);
    self.page.chosen = 2;
    XCTAssertTrue([self.page playChosen]);
    XCTAssertEqual(played, 2);
}

@end
