//
//  LWShelfInterfaceTests.m
//  The shelf as the app uses it: window, menu bar, player and settings together.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <objc/runtime.h>

#import "LWAirPlaySpeakerSearch.h"
#import "LWAppLanguage.h"
#import "LWLevelControl.h"
#import "LWPillButton.h"
#import "LWSettingsView.h"
#import "LWShelfInterface.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfPlayerView.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
#import "LWShelfStage.h"
#import "LWShelfWords.h"
#import "Macros.h"
#import "PlayableMac-Swift.h"

@interface LWShelfInterfaceTests : XCTestCase
@property (nonatomic) LWShelfExample *example;
@property (nonatomic) LWShelfInterface *interface;
@property (nonatomic) LWShelfPlayer *player;
@property (nonatomic) LWQuietPlayer *transport;
@property (nonatomic) LWQuietBrowser *browser;
@property (nonatomic) NSMenu *oldMenu;
@property (nonatomic, readonly) LWShelfView *shelf;
@property (nonatomic, readonly) LWShelfState *state;
@end

@implementation LWShelfInterfaceTests

- (void)setUp {
    self.continueAfterFailure = NO;
    self.oldMenu = NSApp.mainMenu;
    self.example = [LWShelfExample exampleWithSubscriptions:8 others:8];
    self.example.digits[@4] = self.example.podcasts[3].identifier;

    let defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    self.transport = LWQuietPlayer.new;
    self.browser = LWQuietBrowser.new;
    self.player = [[LWShelfPlayer alloc] initWithPlayer:self.transport clock:^{ return CACurrentMediaTime(); }];
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:1 browserFactory:^{ return self.browser; }];
    let sound = [[LWShelfSound alloc] initWithPlayer:self.transport search:search defaults:defaults];
    let settings = [[LWShelfSettings alloc] initWithDefaults:defaults system:LWSettingsSystem.new users:LWUserManager.sharedManager];
    // It never becomes key, stays outside of every screen and pretends to be seen.
    LWShelfWindow *window = [[NSClassFromString(@"LWShelfStageWindow") alloc] initWithShelf:NSView.new autosaveName:@""];
    window.animationBehavior = NSWindowAnimationBehaviorNone;
    [window setValue:@YES forKey:@"pretendsToBeWatched"];
    [window setFrame:NSMakeRect(-9000, 0, 1480, 900) display:NO];
    self.interface = [[LWShelfInterface alloc] initWithWindow:window source:self.example settings:settings player:self.player sound:sound defaults:defaults];
}

- (void)tearDown {
    [self speak:NSBundle.mainBundle.preferredLocalizations.firstObject];
    [self.interface.window orderOut:nil];
    [self.interface.window close];
    self.interface = nil;
    NSApp.mainMenu = self.oldMenu;
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:self.className];
}

- (LWShelfView *)shelf { return (LWShelfView *)self.interface.window.contentView; }
- (LWShelfState *)state { return self.shelf.state; }
- (void)speak:(NSString *)language { [LWAppLanguage useLanguages:@[language] inBundle:NSBundle.mainBundle]; }
- (void)wait:(NSTimeInterval)duration { [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:duration]]; }

- (void)show {
    [self.interface show:nil];
    self.shelf.prefersNoMotion = YES;
    [self wait:0.3];
}

- (NSArray<NSMenuItem *> *)itemsOf:(NSMenu *)menu {
    let items = [NSMutableArray<NSMenuItem *> new];
    for (NSMenuItem *item in menu.itemArray) {
        [items addObject:item];
        if (item.submenu) [items addObjectsFromArray:[self itemsOf:item.submenu]];
    }
    return items;
}

- (NSMenuItem *)itemTitled:(NSString *)title {
    for (NSMenuItem *item in [self itemsOf:NSApp.mainMenu]) if ([item.title isEqualToString:title]) return item;
    return nil;
}

- (void)choose:(NSString *)title {
    let item = [self itemTitled:title];
    XCTAssertNotNil(item, @"%@", title);
    [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
    [self wait:0.3];
}

/// Everything VoiceOver can read in the window and every title of the menu bar.
- (NSString *)everyText {
    let texts = [NSMutableArray<NSString *> new];
    let views = [NSMutableArray<NSView *> arrayWithObject:self.shelf];
    while (views.count) {
        let view = views.lastObject;
        [views removeLastObject];
        [views addObjectsFromArray:view.subviews];
        for (id text in @[view.accessibilityLabel ?: @"", view.accessibilityHelp ?: @"", view.toolTip ?: @"",
                          [view isKindOfClass:NSTextField.class] ? ((NSTextField *)view).stringValue : @""]) [texts addObject:text];
    }
    for (NSMenuItem *item in [self itemsOf:NSApp.mainMenu]) [texts addObject:item.title];
    return [texts componentsJoinedByString:@"\n"];
}

// MARK: - The window

- (void)testTheWindowAppearsOnlyWhenAskedAndComesBackFromTheDock {
    let window = self.interface.window;
    XCTAssertFalse(window.isVisible);
    [self show];
    XCTAssertTrue(window.isVisible);
    [window close];
    XCTAssertFalse(window.isVisible);
    [self show];
    XCTAssertTrue(window.isVisible);
    XCTAssertEqual(window, self.interface.window);
}

// MARK: - A podcast from outside

- (void)testAPodcastOpensInAClosedWindowAndStaysOpenWhenAskedAgain {
    let podcast = self.example.podcasts[12].identifier;
    for (NSUInteger time = 0; time < 2; time++) {
        [self.interface openPodcast:podcast];
        [self wait:0.3];
        XCTAssertTrue(self.interface.window.isVisible);
        XCTAssertEqualObjects(self.state.openBook.identifier, podcast);
        [self.interface.window close];
    }
}

- (void)testAPodcastTakesThePlaceOfAnOpenPage {
    [self show];
    [self.interface openSettings:nil];
    [self.interface openPodcast:self.example.podcasts[2].identifier];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);
    XCTAssertEqualObjects(self.state.openBook, self.example.podcasts[2]);
}

- (void)testAPodcastThatIsNotLoadedYetOpensOnceItArrives {
    let all = self.example.podcasts;
    self.example.podcasts = @[];
    [self.example announceChange];
    [self.interface openPodcast:all[5].identifier];
    XCTAssertNil(self.state.openBook);
    self.example.podcasts = all;
    [self.example announceChange];
    XCTAssertEqualObjects(self.state.openBook.identifier, all[5].identifier);
    [self.shelf close];
    [self.example announceChange];
    XCTAssertNil(self.state.openBook, @"It opens once");
}

- (void)testWhoeverOpensSomethingElseMeanwhileIsNotInterrupted {
    let all = self.example.podcasts;
    self.example.podcasts = @[];
    [self.example announceChange];
    [self.interface openPodcast:all[5].identifier];
    [self.interface openSettings:nil];
    self.example.podcasts = all;
    [self.example announceChange];
    XCTAssertEqual(self.state.openPage, LWShelfPageSettings);
    XCTAssertNil(self.state.openBook);
}

// MARK: - The menu bar

- (void)testTheMenuBarWorksBeforeTheFirstWindow {
    [self choose:NSLocalizedString(@"Settings…", @"")];
    XCTAssertTrue(self.interface.window.isVisible);
    XCTAssertEqual(self.state.openPage, LWShelfPageSettings);
}

- (void)testAboutOpensItsSectionAlsoInOpenSettings {
    let about = [NSString stringWithFormat:NSLocalizedString(@"About %@", @""), @"Playable"];
    let item = [self itemsOf:NSApp.mainMenu][1];
    XCTAssertTrue([item.title hasPrefix:[about substringToIndex:4]]);
    for (NSUInteger time = 0; time < 2; time++) {
        [self choose:item.title];
        let settings = (LWSettingsView *)self.shelf.openContent;
        XCTAssertEqual(settings.openIndex, settings.spines.count - 1);
        [settings openSectionAtIndex:0];
        [self wait:0.3];
    }
}

- (void)testThePlaybackMenuStandsOnceBeforeTheWindowMenu {
    [self speak:@"de"];
    let titles = [NSMutableArray<NSString *> new];
    for (NSMenuItem *item in NSApp.mainMenu.itemArray) [titles addObject:item.submenu.title];
    XCTAssertEqualObjects([titles subarrayWithRange:NSMakeRange(1, titles.count - 1)],
                          (@[@"Podcasts", @"Bearbeiten", @"Ansicht", @"Wiedergabe", @"Fenster", @"Hilfe"]));
}

// MARK: - Another language

- (void)testTheSentenceAboutSeveralBroadcastsFollowsTheLanguage {
    [self show];
    // The first language of the test host is one of the two, so both are checked.
    for (NSArray<NSString *> *expected in @[@[@"de", @" und ", @" sind jetzt live."], @[@"en", @" and ", @" are live now."]]) {
        [self speak:expected[0]];
        [self wait:0.3];
        let podcasts = [self.example.podcasts subarrayWithRange:NSMakeRange(4, 2)];
        for (LWShelfPodcast *podcast in podcasts) podcast.broadcast = LWShelfBroadcastLive;
        [self.example announceChange];
        [self wait:0.2];
        NSString *said = [[self.interface.window valueForKey:@"announcements"] lastObject];
        XCTAssertTrue([said containsString:expected[1]], @"%@", said);
        XCTAssertTrue([said hasSuffix:expected[2]], @"%@", said);
        for (LWShelfPodcast *podcast in podcasts) podcast.broadcast = LWShelfBroadcastNone;
        [self.example announceChange];
        [self wait:0.2];
    }
}

- (void)testAnotherLanguageReachesEverythingAndLeavesTheSoundAlone {
    [self speak:@"en"];
    [self show];
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
    [self.transport.lastStream arrive];
    [self.player stopAfter:600];
    [self.interface openSettings:nil];
    [self wait:0.3];
    [(LWSettingsView *)self.shelf.openContent openSectionAtIndex:3];
    [self wait:0.3];
    let streams = self.transport.streams.count;
    let window = self.interface.window;
    let delay = self.player.state.stopDelay;
    let english = [self everyText];
    XCTAssertTrue([english containsString:@"Language"]);

    [self speak:@"de"];
    [self wait:0.3];
    let german = [self everyText];
    XCTAssertTrue([german containsString:@"Sprache"]);
    XCTAssertEqual(self.state.openPage, LWShelfPageSettings);
    XCTAssertEqual(((LWSettingsView *)self.shelf.openContent).openIndex, 3U);
    XCTAssertEqual(self.interface.window, window);
    XCTAssertEqual(self.transport.streams.count, streams);
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPlaying);
    XCTAssertEqual(delay, 600);
    XCTAssertEqual(self.player.state.stopDelay, delay);
    XCTAssertEqual(self.interface.playerView.superview, self.shelf);

    // Whatever has two versions stands there in the new one.
    let own = [NSSet setWithArray:[german componentsSeparatedByString:@"\n"]];
    for (NSString *table in @[@"Localizable", @"Settings"]) {
        NSDictionary<NSString *, NSString *> *from = [self textsOf:@"en" table:table], *to = [self textsOf:@"de" table:table];
        for (NSString *key in from) {
            if ([from[key] isEqualToString:to[key]] || from[key].length < 4 || ![to[key] length] || [to.allValues containsObject:from[key]]) continue;
            XCTAssertFalse([own containsObject:from[key]], @"%@ stayed English", from[key]);
        }
    }
}

- (void)testThePageAboutPlayableFollowsTheLanguage {
    [self speak:@"en"];
    let story = LWAboutTexts.story.firstObject.string, project = LWAboutTexts.projects.firstObject.detail, typeface = LWAboutTexts.thanks.lastObject.detail;
    [self speak:@"de"];
    XCTAssertNotEqualObjects(LWAboutTexts.story.firstObject.string, story);
    XCTAssertNotEqualObjects(LWAboutTexts.projects.firstObject.detail, project);
    XCTAssertNotEqualObjects(LWAboutTexts.thanks.lastObject.detail, typeface);
}

- (void)testTheRowOfTheLanguageChangesTheOpenShelf {
    [self speak:@"en"];
    [self show];
    [self.interface openSettings:nil];
    [self wait:0.3];
    [(LWSettingsView *)self.shelf.openContent openSectionAtIndex:3];
    [self wait:0.3];
    XCTAssertTrue([self press:@"Deutsch" in:self.shelf]);
    [self wait:0.3];
    XCTAssertTrue([self.everyText containsString:@"Sprache"]);
}

- (BOOL)press:(NSString *)label in:(NSView *)root {
    if ([root.accessibilityLabel isEqualToString:label] && [root isKindOfClass:LWPillButton.class]) {
        [root accessibilityPerformPress];
        return YES;
    }
    for (NSView *view in root.subviews) if ([self press:label in:view]) return YES;
    return NO;
}

- (NSDictionary<NSString *, NSString *> *)textsOf:(NSString *)language table:(NSString *)table {
    let url = [NSBundle.mainBundle URLForResource:table withExtension:@"strings" subdirectory:nil localization:language];
    return [NSDictionary dictionaryWithContentsOfURL:url] ?: @{};
}

- (void)testAnotherLanguageKeepsWhatWasOpenSearchedAndPressed {
    [self show];
    self.shelf.search(@"pod");
    [self wait:0.4];
    let field = self.interface.window.firstResponder;
    XCTAssertTrue([field isKindOfClass:NSText.class]);
    let text = ((NSText *)field).string;
    [self speak:@"de"];
    [self wait:0.4];
    XCTAssertEqual(self.state.openPage, LWShelfPageSearch);
    XCTAssertEqualObjects(((NSText *)self.interface.window.firstResponder).string, text);

    [self.interface openPodcast:self.example.podcasts[12].identifier];
    [self wait:0.3];
    let focus = self.shelf.spines[1];
    [self.interface.window makeFirstResponder:focus];
    [self speak:@"en"];
    [self wait:0.3];
    XCTAssertEqualObjects(self.state.openBook, self.example.podcasts[12]);
    XCTAssertEqual(self.interface.window.firstResponder, self.shelf.spines[1]);
    XCTAssertNotEqual(self.shelf.spines[1], focus);
}

- (void)testAnotherLanguageLetsTheOldShelfGo {
    NSHashTable<NSView *> *views = NSHashTable.weakObjectsHashTable;
    @autoreleasepool {
        [self show];
        [self.transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
        [self.player toggleSoundPage];
        [self wait:0.3];
    }
    for (NSUInteger round = 0; round < 6; round++) @autoreleasepool {
        [views addObject:self.shelf];
        [views addObject:self.interface.playerView];
        [self speak:round % 2 ? @"en" : @"de"];
        [self wait:0.5];
    }
    // AppKit keeps what a window showed first until the test ends. None of the later ones may stay.
    XCTAssertLessThanOrEqual(views.allObjects.count, 2U);
    XCTAssertEqual(self.browser.starts, self.browser.stops + 1, @"The search for speakers goes on in the new page");
}

- (void)testAnotherLanguageInAClosedWindowDoesNotOpenIt {
    [self speak:@"de"];
    XCTAssertFalse(self.interface.window.isVisible);
    [self choose:@"Einstellungen…"];
    XCTAssertEqual(self.state.openPage, LWShelfPageSettings);
}

- (void)testDistancesInTimeFollowTheLanguage {
    let podcast = [[LWShelfPodcast alloc] initWithIdentifier:@"a" name:@"A"];
    let now = NSDate.date;
    podcast.lastActivity = [now dateByAddingTimeInterval:-3 * 86400];
    [self speak:@"en"];
    XCTAssertTrue([[LWShelfWords factsOfPodcast:podcast now:now] containsString:@"3 days ago"]);
    [self speak:@"de"];
    XCTAssertTrue([[LWShelfWords factsOfPodcast:podcast now:now] containsString:@"vor 3 Tagen"]);
}

- (void)testTheSpokenLengthFollowsTheLanguage {
    let podcast = [[LWShelfPodcast alloc] initWithIdentifier:@"a" name:@"A"];
    let now = NSDate.date;
    podcast.broadcast = LWShelfBroadcastLive;
    podcast.liveSince = [now dateByAddingTimeInterval:-125 * 60];
    [self speak:@"en"];
    XCTAssertEqualObjects([LWShelfWords labelOfPodcast:podcast now:now], @"A, Live for 2 hours, 5 minutes");
    [self speak:@"de"];
    let german = [LWShelfWords labelOfPodcast:podcast now:now];
    XCTAssertTrue([german containsString:@"2 Stunden"] && [german containsString:@"5 Minuten"], @"%@", german);
}

/// Some regions write numbers alike in both languages, so the device pretends to be in the United States.
- (void)testNumbersFollowTheLanguage {
    let podcast = [[LWShelfPodcast alloc] initWithIdentifier:@"a" name:@"A"];
    podcast.followers = 12345;
    let current = class_getClassMethod(NSLocale.class, @selector(currentLocale));
    let american = [NSLocale localeWithLocaleIdentifier:@"en_US"];
    let before = method_setImplementation(current, imp_implementationWithBlock(^(Class owner) { return american; }));
    [self addTeardownBlock:^{ method_setImplementation(current, before); }];
    let level = [[LWLevelControl alloc] initWithName:@"A"];
    level.level = 0.5;
    for (NSArray<NSString *> *expected in @[@[@"en", @"12,345", @"50%"], @[@"de", @"12,345", @"50\u00a0%"]]) {
        [self speak:expected[0]];
        XCTAssertTrue([[LWShelfWords factsOfPodcast:podcast now:NSDate.date] containsString:expected[1]], @"%@", expected);
        XCTAssertEqualObjects(level.accessibilityValueDescription, expected[2]);
    }
}

// MARK: - For the eye

/// `TEST_RUNNER_SHELF_PICTURES=1 Scripts/run-tests.sh LWShelfInterfaceTests/testPictures` leaves them in the temporary folder of the test host.
- (void)testPictures {
    XCTSkipUnless(NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"], @"Only on request");

    [self show];
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
    [self.transport.lastStream arrive];
    for (NSString *language in @[@"en", @"de"]) for (NSAppearanceName look in @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]) {
        [self speak:language];
        self.interface.window.appearance = [NSAppearance appearanceNamed:look];
        for (NSNumber *page in @[@(LWShelfPageToday), @(LWShelfPageBrowse), @(LWShelfPageSettings)]) {
            if (self.state.openPage != page.integerValue) [self.shelf togglePage:page.integerValue];
            [self wait:1.5];
            let picture = [LWShelfStage pictureOfWindow:self.interface.window];
            [LWShelfStage keepPicture:picture named:[NSString stringWithFormat:@"interface-%@-%@-%@", page, language, look == NSAppearanceNameAqua ? @"light" : @"dark"]];
        }
        [self.shelf togglePage:LWShelfPageSettings];
    }
}

@end
