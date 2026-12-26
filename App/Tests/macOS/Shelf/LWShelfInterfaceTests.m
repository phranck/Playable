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
#import "LWBrowseSheet.h"
#import "LWMarkedLabel.h"
#import "LWPillButton.h"
#import "LWSettingsView.h"
#import "LWPlayerHost.h"
#import "LWShelfInterface.h"
#import "LWShelfLayout.h"
#import "LWShelfNotice.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfSettings.h"
#import "LWShelfSorting.h"
#import "LWShelfSound.h"
#import "LWShelfStage.h"
#import "LWShelfWords.h"
#import "LWPodcastLibrary.h"
#import "LWWebLoader.h"
#import "Macros.h"
#import "PlayableMac-Swift.h"

/// A library whose database had to be put aside.
@interface LWDamagedLibrary : LWPodcastLibrary
@property (nonatomic) NSURL *aside;
@property (nonatomic) BOOL comesFromTheFuture;
@end
@implementation LWDamagedLibrary
- (BOOL)isNewer { return self.comesFromTheFuture; }
- (NSURL *)damagedFile { return self.aside; }
- (void)forgetDamagedFile { self.aside = nil; }
@end

@interface LWShelfInterface (Library)
- (void)setLibrary:(LWPodcastLibrary *)library;
@end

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

/// Waits until something is so, at most ten seconds. A busy Mac needs longer than any fixed time.
- (BOOL)waitFor:(BOOL (^)(void))condition {
    let end = CACurrentMediaTime() + 10;
    while (!condition()) {
        if (CACurrentMediaTime() > end) return NO;
        [self wait:0.01];
    }
    return YES;
}

/// The order lies in the defaults of the app, and a shelf in another language has it as well.
- (void)testTheShelfStandsInTheOrderThatWasKept {
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    let books = [NSMutableArray<NSString *> arrayWithArray:[self.state.books valueForKey:@"identifier"]];
    let wanted = books.reverseObjectEnumerator.allObjects;
    let sorting = self.shelf.sorting;
    [sorting arrangeLeft:[wanted subarrayWithRange:NSMakeRange(0, 3)] right:[wanted subarrayWithRange:NSMakeRange(3, wanted.count - 3)] moved:wanted[0]];
    [sorting commit];
    [self speak:@"de"];
    XCTAssertEqualObjects([self.state.books valueForKey:@"identifier"], wanted);
    XCTAssertEqualObjects([[LWShelfSorting alloc] initWithDefaults:defaults].ownOrder, sorting.ownOrder);
}

/// The shelf in another language takes the place of one whose book is in the hand.
- (void)testAShelfThatGoesPutsItsBookBack {
    [self show];
    let last = self.shelf;
    let order = [self.state.books valueForKey:@"identifier"];
    let window = self.interface.window;
    let spine = ((NSDictionary<NSString *, LWBookSpineView *> *)[last valueForKey:@"books"])[order[2]];
    NSPoint point = [spine convertPoint:NSMakePoint(NSMidX(spine.bounds), NSMidY(spine.bounds)) toView:nil];
    NSEvent *(^event)(NSEventType, CGFloat) = ^(NSEventType type, CGFloat way) {
        return [NSEvent mouseEventWithType:type location:NSMakePoint(point.x + way, point.y) modifierFlags:0 timestamp:0 windowNumber:window.windowNumber
                                   context:nil eventNumber:0 clickCount:1 pressure:1];
    };
    [window sendEvent:event(NSEventTypeLeftMouseDown, 0)];
    XCTAssertTrue([self waitFor:^{ return (BOOL)([last valueForKey:@"carried"] != nil); }]);
    [window sendEvent:event(NSEventTypeLeftMouseDragged, 150)];
    XCTAssertNotEqualObjects([self.state.books valueForKey:@"identifier"], order);
    [self speak:@"de"];
    XCTAssertNotEqual(self.shelf, last);
    XCTAssertNil([last valueForKey:@"carried"]);
    XCTAssertEqualObjects([self.state.books valueForKey:@"identifier"], order);
}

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
                          [view isKindOfClass:NSTextField.class] || [view isKindOfClass:LWMarkedLabel.class] ? [view valueForKey:@"stringValue"] : @""]) [texts addObject:text];
    }
    for (NSMenuItem *item in [self itemsOf:NSApp.mainMenu]) [texts addObject:item.title];
    return [texts componentsJoinedByString:@"\n"];
}

// MARK: - The window

- (void)testNothingInTheWholeAppCoversTheFixedSpines {
    [self show];
    let window = self.interface.window;
    NSUInteger tried = 0;
    for (CGFloat x = 20; x < 3 * LWShelfSpineWidth; x += LWShelfSpineWidth) {
        // Above the buttons for the search and the settings.
        for (CGFloat y = 130; y < 865; y += 15) {
            for (NSNumber *step in @[@0, @9, @(-1)]) {
                let type = step.integerValue < 0 ? NSEventTypeLeftMouseUp : step.integerValue ? NSEventTypeLeftMouseDragged : NSEventTypeLeftMouseDown;
                [window sendEvent:[NSEvent mouseEventWithType:type location:NSMakePoint(x + fabs(step.doubleValue), y) modifierFlags:0 timestamp:0
                                                 windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
            }
            tried++;
        }
    }
    XCTAssertEqual([[window valueForKey:@"drags"] count], tried);
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);
}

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

/// macOS moves nothing whilst the display sleeps, and the window has to be there all the same.
- (void)testTheWindowFadesInWhenItOpensAndOnlyThen {
    let window = self.interface.window;
    for (NSUInteger time = 0; time < 2; time++) {
        [self.interface show:nil];
        XCTAssertTrue(window.isVisible);
        XCTAssertLessThan(window.alphaValue, 0.5);
        XCTAssertTrue([self waitFor:^{ return (BOOL)(window.alphaValue == 1); }]);
        [self.interface show:nil];
        XCTAssertEqual(window.alphaValue, 1, @"A window that is there stays");
        [window close];
    }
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

/// Takes every podcast away, as before the first answer of the server or without a connection.
- (NSArray<LWShelfPodcast *> *)loseThePodcasts:(LWShelfSupply)supply {
    let all = self.example.podcasts;
    self.example.podcasts = @[];
    self.example.supply = supply;
    [self.example announceChange];
    return all;
}

- (void)deliver:(NSArray<LWShelfPodcast *> *)podcasts {
    self.example.podcasts = podcasts;
    self.example.supply = LWShelfSupplyReady;
    [self.example announceChange];
}

/// What the shelf says at its lower edge, or `nil`.
- (NSString *)notice {
    for (NSView *view in self.shelf.subviews) if ([view isKindOfClass:LWShelfNotice.class]) return ((LWShelfNotice *)view).text;
    return nil;
}

- (void)testAPodcastThatIsNotLoadedYetOpensOnceItArrives {
    for (NSNumber *supply in @[@(LWShelfSupplyLoading), @(LWShelfSupplyOffline), @(LWShelfSupplyUnreachable)]) {
        let all = [self loseThePodcasts:supply.integerValue];
        [self.interface openPodcast:all[5].identifier];
        XCTAssertNil(self.state.openBook);
        XCTAssertNil(self.notice, @"Nobody knows yet");
        [self deliver:all];
        XCTAssertEqualObjects(self.state.openBook.identifier, all[5].identifier);
        [self.shelf close];
        [self.example announceChange];
        XCTAssertNil(self.state.openBook, @"It opens once");
    }
}

- (void)testAPodcastMissingFromTheLoadedCatalogIsToldAndForgotten {
    for (NSArray<NSString *> *expected in @[@[@"en", @"Playable can't find this podcast."], @[@"de", @"Playable findet diesen Podcast nicht."]]) {
        [self speak:expected[0]];
        [self.interface openPodcast:@"later"];
        XCTAssertTrue(self.interface.window.isVisible);
        XCTAssertEqualObjects(self.notice, expected[1]);
        XCTAssertNil(self.state.openBook);

        let before = self.example.podcasts;
        [self deliver:[before arrayByAddingObject:[[LWShelfPodcast alloc] initWithIdentifier:@"later" name:@"Later"]]];
        XCTAssertNil(self.state.openBook, @"Nothing opens by surprise");
        [self deliver:before];
    }
}

- (void)testAPodcastMissingOnceTheCatalogArrivesIsToldAndForgotten {
    let all = [self loseThePodcasts:LWShelfSupplyLoading];
    [self.interface openPodcast:@"later"];
    XCTAssertNil(self.notice);
    [self deliver:all];
    XCTAssertNotNil(self.notice);
    [self deliver:[all arrayByAddingObject:[[LWShelfPodcast alloc] initWithIdentifier:@"later" name:@"Later"]]];
    XCTAssertNil(self.state.openBook);
}

- (void)testANewerRequestReplacesTheOneThatWaits {
    let all = [self loseThePodcasts:LWShelfSupplyOffline];
    [self.interface openPodcast:all[5].identifier];
    [self.interface openPodcast:all[6].identifier];
    [self deliver:all];
    XCTAssertEqualObjects(self.state.openBook.identifier, all[6].identifier);
}

/// The listener may also be done with something by the time the podcast arrives, so nothing has to be open any more.
- (void)testWhateverTheListenerDoesMeanwhileEndsTheWaiting {
    let window = self.interface.window;
    NSEvent *(^key)(void) = ^{ return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:window.windowNumber
                                                       context:nil characters:@"\t" charactersIgnoringModifiers:@"\t" isARepeat:NO keyCode:48]; };
    NSEvent *(^click)(void) = ^{ return [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(-50, -50) modifierFlags:0 timestamp:0
                                                      windowNumber:window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]; };
    NSDictionary<NSString *, dispatch_block_t> *deeds = @{
        @"a page opened and closed": ^{ [self.interface openSettings:nil]; [self.shelf close]; },
        @"a key": ^{ [window sendEvent:key()]; },
        @"a click": ^{ [window sendEvent:click()]; },
        @"the large player": ^{ [self.interface.host togglePlayerSize:nil]; [self.interface.host togglePlayerSize:nil]; },
        @"the closed window": ^{ [window close]; },
    };
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
    [self.transport.lastStream arrive];
    [self show];
    for (NSString *deed in deeds) {
        let all = [self loseThePodcasts:LWShelfSupplyOffline];
        [self.interface openPodcast:all[5].identifier];
        deeds[deed]();
        let wasVisible = window.isVisible;
        [self deliver:all];
        XCTAssertNil(self.state.openBook, @"%@", deed);
        XCTAssertEqual(window.isVisible, wasVisible, @"%@", deed);
    }
}

- (void)testWaitingGoesOnInAnotherLanguage {
    [self speak:@"en"];
    let all = [self loseThePodcasts:LWShelfSupplyLoading];
    [self.interface openPodcast:all[5].identifier];
    [self speak:@"de"];
    [self deliver:all];
    XCTAssertEqualObjects(self.state.openBook.identifier, all[5].identifier);
}

- (void)testAPodcastAskedForFromOutsideForgetsThePageBehind {
    [self show];
    [self.shelf togglePage:LWShelfPageBrowse];
    [self.shelf openBookFromPage:self.example.podcasts[5].identifier];
    [self wait:0.3];
    [self.interface openPodcast:self.example.podcasts[6].identifier];
    [self wait:0.3];
    XCTAssertEqualObjects(self.state.openBook, self.example.podcasts[6]);
    [self.shelf goBack];
    [self wait:0.3];
    XCTAssertNil(self.state.openBook);
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);
}

- (void)testABookLeadsBackToItsPageInAnotherLanguage {
    [self speak:@"en"];
    [self show];
    [self.shelf togglePage:LWShelfPageBrowse];
    [self.shelf openBookFromPage:self.example.podcasts[5].identifier];
    [self speak:@"de"];
    XCTAssertEqualObjects(self.state.openBook.identifier, self.example.podcasts[5].identifier);
    [self wait:0.5];
    [self.shelf goBack];
    [self wait:0.5];
    XCTAssertEqual(self.state.openPage, LWShelfPageBrowse);
    XCTAssertTrue([self.shelf.openContent isKindOfClass:LWBrowseSheet.class]);
}

- (void)testWhoeverOpensSomethingElseMeanwhileIsNotInterrupted {
    let all = [self loseThePodcasts:LWShelfSupplyLoading];
    [self.interface openPodcast:all[5].identifier];
    [self.interface openSettings:nil];
    [self deliver:all];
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
    [self.interface openSettings:nil];
    [self wait:0.3];
    [(LWSettingsView *)self.shelf.openContent openSectionAtIndex:3];
    [self wait:0.3];
    let streams = self.transport.streams.count;
    let window = self.interface.window;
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
    XCTAssertEqual(self.interface.host.slot.superview, self.shelf);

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

- (void)testTheGridInBrowseSurvivesAnotherLanguage {
    [self speak:@"en"];
    [self show];
    [self.shelf togglePage:LWShelfPageBrowse];
    // The sheet comes only once everything is painted.
    XCTAssertTrue([self waitFor:^BOOL{ return [self press:@"Grid" in:self.shelf]; }]);
    XCTAssertTrue([self.everyText containsString:@" ago"]);
    [self speak:@"de"];
    XCTAssertTrue([self waitFor:^BOOL{ return self.shelf.openContent.window && [self.everyText containsString:@"vor "]; }]);
    XCTAssertTrue(((LWBrowseSheet *)self.shelf.openContent).showsGrid);
    let texts = [self.everyText componentsSeparatedByString:@"\n"];
    XCTAssertTrue([texts containsObject:@"Liste"] && [texts containsObject:@"Raster"]);
    XCTAssertFalse([texts containsObject:@"List"] || [texts containsObject:@"Grid"]);
    XCTAssertTrue([self.everyText containsString:@"vor "] && ![self.everyText containsString:@" ago"], @"The tiles as well");
}

- (void)testThePageAboutPlayableFollowsTheLanguage {
    [self speak:@"en"];
    let story = LWAboutTexts.story.firstObject.string, project = LWAboutTexts.projects.firstObject.detail, typeface = LWAboutTexts.thanks.lastObject.detail;
    [self speak:@"de"];
    XCTAssertNotEqualObjects(LWAboutTexts.story.firstObject.string, story);
    XCTAssertNotEqualObjects(LWAboutTexts.projects.firstObject.detail, project);
    XCTAssertNotEqualObjects(LWAboutTexts.thanks.lastObject.detail, typeface);
}

- (void)testTheRowOfTheOrderSortsTheOpenShelf {
    [self speak:@"en"];
    [self show];
    [self.interface openSettings:nil];
    [self wait:0.3];
    let alphabet = [self.shelf.state.books valueForKey:@"identifier"];
    XCTAssertTrue([self press:@"Color" in:self.shelf]);
    XCTAssertNotEqualObjects([self.shelf.state.books valueForKey:@"identifier"], alphabet);
    [self speak:@"de"];
    XCTAssertEqual(self.shelf.sorting.kind, LWShelfOrderKindColor);
    XCTAssertTrue([self press:@"Alphabet" in:self.shelf]);
    XCTAssertEqualObjects([self.shelf.state.books valueForKey:@"identifier"], alphabet);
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
        [self.player toggleSpeakers];
        [self wait:0.3];
    }
    for (NSUInteger round = 0; round < 6; round++) @autoreleasepool {
        [views addObject:self.shelf];
        [views addObject:self.interface.host.slot];
        [self speak:round % 2 ? @"en" : @"de"];
        [self wait:0.5];
    }
    // AppKit keeps what a window showed first until the test ends. None of the later ones may stay.
    XCTAssertLessThanOrEqual(views.allObjects.count, 2U);
    XCTAssertEqual(self.browser.starts, self.browser.stops + 1, @"The search for speakers goes on in the new shelf");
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
    for (NSArray<NSString *> *expected in @[@[@"en", @"12,345"], @[@"de", @"12,345"]]) {
        [self speak:expected[0]];
        XCTAssertTrue([[LWShelfWords factsOfPodcast:podcast now:NSDate.date] containsString:expected[1]], @"%@", expected);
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

- (void)testADamagedDatabaseIsToldOnceTheWindowIsSeen {
    let folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    LWDamagedLibrary *library = [[LWDamagedLibrary alloc] initWithFolder:folder loader:[[LWWebLoader alloc] initWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration isLocal:nil]];
    [self addTeardownBlock:^{
        [library close];
        [NSFileManager.defaultManager removeItemAtURL:folder error:nil];
    }];
    library.aside = folder;
    [self.interface setLibrary:library];
    [self show];
    [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastLibraryDidChangeNotification object:library];
    XCTAssertNil(library.aside);
    XCTAssertEqualObjects([self notice], NSLocalizedString(@"The list of your episodes was damaged. Playable reads it again.", nil));

    library.comesFromTheFuture = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPodcastLibraryDidChangeNotification object:library];
    XCTAssertEqualObjects([self notice], NSLocalizedString(@"A newer version of Playable made the list of your episodes. Update Playable to see them again.", nil));
}

@end
