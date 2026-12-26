//
//  LWShelfCommandsTests.m
//  Everything the keyboard and the menu bar do in the shelf, pressed as the system presses it.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWAirPlaySpeakerSearch.h"
#import "LWSettingsText.h"
#import "LWShelfCommands.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerFixture.h"
#import "LWPlayerHost.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
#import "LWShelfInterface.h"
#import "LWShelfStage.h"
#import "LWShortcutOverlay.h"
#import "LWShortcutMap.h"
#import "NSApplication+MainMenu.h"

static NSString *Arrow(unichar key) { return [NSString stringWithCharacters:&key length:1]; }

/// Stands in for the interface around the commands of a stage.
@interface LWShelfMenuOwner : NSObject
@property (nonatomic) LWShelfCommands *commands;
@property (nonatomic) LWPlayerHost *host;
@end

@implementation LWShelfMenuOwner
@end

@interface LWShelfCommandsTests : XCTestCase
@property (nonatomic) LWShelfStage *stage;
@property (nonatomic, readonly) LWShelfView *shelf;
@property (nonatomic, readonly) LWShelfState *state;
@property (nonatomic) LWShelfPlayer *player;
@property (nonatomic) LWPlayerHost *host;
@property (nonatomic) LWQuietPlayer *transport;
@property (nonatomic) NSMenu *oldMenu;
@end

@implementation LWShelfCommandsTests

- (void)setUp {
    self.continueAfterFailure = NO;
    self.oldMenu = NSApp.mainMenu;
    let example = [LWShelfExample exampleWithSubscriptions:8 others:8];
    example.providesPages = YES;
    example.digits[@4] = example.podcasts[3].identifier;
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1480, 900) example:example dark:NO];
    self.shelf.prefersNoMotion = YES;
    let settings = [[LWShelfSettings alloc] initWithDefaults:[[NSUserDefaults alloc] initWithSuiteName:self.className] system:LWSettingsSystem.new users:LWUserManager.sharedManager];
    [self.shelf setContentProvider:^NSView *{ return [settings makeView]; } forPage:LWShelfPageSettings];
}

- (void)tearDown {
    NSApp.mainMenu = self.oldMenu;
    [self.stage close];
    self.host = nil;
    self.stage = nil;
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:self.className];
}

- (LWShelfView *)shelf { return self.stage.shelf; }
- (LWShelfState *)state { return self.stage.shelf.state; }

- (void)press:(NSString *)key with:(NSEventModifierFlags)modifiers {
    [self.stage press:key modifiers:modifiers];
    [self.stage wait:0.25];
}

- (void)command:(NSString *)key { [self press:key with:NSEventModifierFlagCommand]; }

- (void)listen {
    self.transport = LWQuietPlayer.new;
    self.player = [[LWShelfPlayer alloc] initWithPlayer:self.transport clock:^{ return CACurrentMediaTime(); }];
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:1 browserFactory:^{ return LWQuietBrowser.new; }];
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    let sound = [[LWShelfSound alloc] initWithPlayer:self.transport search:search defaults:defaults];
    self.host = [[LWPlayerHost alloc] initWithPlayer:self.player sound:sound defaults:defaults];
    [self.host enterShelf:self.shelf];
    self.stage.commands.player = self.host;
    [self.transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
    [self.stage wait:0.25];
}

// MARK: - Opening

- (void)testDigitsOpenThePagesAndNeverCloseThem {
    NSDictionary<NSString *, NSNumber *> *pages = @{@"1": @(LWShelfPageToday), @"2": @(LWShelfPageAllPodcasts), @"3": @(LWShelfPageBrowse),
                                                    @"f": @(LWShelfPageSearch), @",": @(LWShelfPageSettings)};
    for (NSString *key in @[@"1", @"2", @"3", @"f", @","]) {
        for (NSUInteger time = 0; time < 2; time++) {
            [self command:key];
            XCTAssertEqual(self.state.openPage, pages[key].integerValue, @"%@", key);
        }
    }
}

- (void)testADigitOpensItsPodcastAndAFreeOneNothing {
    [self command:@"5"];
    XCTAssertNil(self.state.openBook);
    for (NSUInteger time = 0; time < 2; time++) {
        [self command:@"4"];
        XCTAssertEqualObjects(self.state.openBook.identifier, self.stage.example.digits[@4]);
    }
}

- (void)testInTheSettingsTheDigitsAndArrowsBelongToTheSections {
    [self command:@","];
    LWSettingsView *settings = (LWSettingsView *)self.shelf.openContent;
    [self command:@"2"];
    XCTAssertEqual(settings.openIndex, 1U);
    [self press:Arrow(NSRightArrowFunctionKey) with:0];
    XCTAssertEqual(settings.openIndex, 2U);
    [self press:Arrow(NSLeftArrowFunctionKey) with:0];
    [self press:Arrow(NSLeftArrowFunctionKey) with:0];
    [self press:Arrow(NSLeftArrowFunctionKey) with:0];
    XCTAssertEqual(settings.openIndex, 0U);
    [self command:@"9"];
    XCTAssertEqual(settings.openIndex, 0U);
    XCTAssertEqual(self.state.openPage, LWShelfPageSettings);
}

- (void)testAControlWithTheFocusKeepsItsArrows {
    [self command:@","];
    [self command:@"2"];
    LWSettingsView *settings = (LWSettingsView *)self.shelf.openContent;
    let control = [self.stage viewsOfClass:NSClassFromString(@"LWChoicePill") in:settings].firstObject;
    [self.stage.window makeFirstResponder:control];
    [self press:Arrow(NSRightArrowFunctionKey) with:0];
    XCTAssertEqual(settings.openIndex, 1U);
}

- (void)testCommandWithAnArrowOpensTheSpineBeside {
    let left = Arrow(NSLeftArrowFunctionKey), right = Arrow(NSRightArrowFunctionKey);
    [self command:left];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone, @"Nothing lies further left");
    for (NSNumber *page in @[@(LWShelfPageToday), @(LWShelfPageAllPodcasts), @(LWShelfPageBrowse)]) {
        [self command:right];
        XCTAssertEqual(self.state.openPage, page.integerValue);
    }
    [self command:right];
    XCTAssertEqualObjects(self.state.openBook, self.state.books.firstObject);
    [self command:right];
    XCTAssertEqualObjects(self.state.openBook, self.state.books[1]);
    [self command:left];
    [self command:left];
    XCTAssertEqual(self.state.openPage, LWShelfPageBrowse);

    [self command:@"4"];
    let last = self.state.books.lastObject;
    for (NSUInteger i = 0; i < self.state.books.count + 2; i++) [self command:right];
    XCTAssertEqualObjects(self.state.openBook, last, @"The last one stays");
}

// MARK: - Focus

- (void)testArrowsMoveTheFocusAlongTheShelfAndShowIt {
    [self.stage.window makeFirstResponder:self.shelf];
    let spines = self.shelf.spines;
    XCTAssertEqual(spines.count, 3 + self.state.books.count);
    for (NSUInteger i = 0; i < spines.count + 1; i++) {
        [self.stage press:Arrow(NSRightArrowFunctionKey) modifiers:0];
        let here = spines[MIN(i, spines.count - 1)];
        XCTAssertEqual(self.stage.window.firstResponder, here);
        XCTAssertGreaterThan(here.layer.borderWidth, 0);
    }
    [self.stage press:Arrow(NSLeftArrowFunctionKey) modifiers:0];
    XCTAssertEqual(self.stage.window.firstResponder, spines[spines.count - 2]);
    [self press:@"\r" with:0];
    XCTAssertEqualObjects(self.state.openBook, self.state.books[self.state.books.count - 2]);
}

- (void)testAnArrowStartsBesideWhatIsOpen {
    [self command:@"4"];
    [self press:Arrow(NSRightArrowFunctionKey) with:0];
    let index = [[self.state.books valueForKey:@"identifier"] indexOfObject:self.stage.example.digits[@4]];
    XCTAssertEqual(self.stage.window.firstResponder, self.shelf.spines[3 + index + 1]);
}

- (void)testATextKeepsItsKeys {
    [self command:@"f"];
    XCTAssertTrue([self.stage.window.firstResponder isKindOfClass:NSText.class]);
    for (NSNumber *key in @[@(NSLeftArrowFunctionKey), @(NSRightArrowFunctionKey)]) {
        [self command:Arrow(key.unsignedShortValue)];
        [self press:Arrow(key.unsignedShortValue) with:0];
    }
    [self press:@"a" with:0];
    [self press:@" " with:0];
    [self press:@"b" with:0];
    XCTAssertEqual(self.state.openPage, LWShelfPageSearch);
    XCTAssertEqualObjects(((NSText *)self.stage.window.firstResponder).string, @"a b");
    [self command:@"1"];
    XCTAssertEqual(self.state.openPage, LWShelfPageToday, @"No text needs this one");
}

// MARK: - One level back

- (void)testEscapeGoesBackOneLevelAtATime {
    [self command:@"4"];
    [self listen];
    [self command:@"p"];
    [self.host togglePlayerSpeakers:nil];
    [self.stage wait:0.25];
    [self command:@"4"];
    [self press:@"\x1b" with:0];
    XCTAssertNil(self.state.openBook);
    [self press:@"\x1b" with:0];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
    [self press:@"\x1b" with:0];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall, @"The small one stays");
}

- (void)testEscapeInThePlayer {
    [self listen];
    [self command:@"p"];
    [self.host togglePlayerSpeakers:nil];
    [self.stage wait:0.25];
    for (NSNumber *form in @[@(LWShelfPlayerFormLarge), @(LWShelfPlayerFormSmall), @(LWShelfPlayerFormSmall)]) {
        [self press:@"\x1b" with:0];
        XCTAssertEqual(self.player.state.form, form.integerValue);
    }
}

- (void)testEscapeInTheSearchClosesOnlyTheSearch {
    [self command:@"f"];
    [self escape];
    XCTAssertEqual(self.state.openPage, LWShelfPageNone);
}

/// Presses the real key, which a field with the focus gets first.
- (void)escape {
    let escape = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:self.stage.window.windowNumber
                                   context:nil characters:@"\x1b" charactersIgnoringModifiers:@"\x1b" isARepeat:NO keyCode:53];
    [self.stage.window sendEvent:escape];
    [self.stage wait:0.25];
}

/// Whatever is open together, the key closes the level its badge stands at.
- (void)testEscapeClosesTheLevelThatHasItsBadge {
    let overlay = self.stage.commands.overlay;
    overlay.isUndisturbed = ^BOOL(__unused NSTimeInterval duration) { return YES; };
    [self listen];
    for (NSString *key in @[@"f", @"1", @"2", @"4"]) {
        [self command:key];
        [self command:@"p"];
        XCTAssertEqual(self.player.state.form, LWShelfPlayerFormLarge, @"%@", key);
        for (NSUInteger level = 0; level < 2; level++) {
            [self.stage hold:NSEventModifierFlagCommand];
            [self.stage wait:0.7];
            var badge = CGRectNull;
            for (LWShortcutSpot *spot in overlay.shown) if (spot.shortcut.command == LWShortcutCommandGoBack) badge = spot.frame;
            [self.stage hold:0];
            XCTAssertFalse(CGRectIsNull(badge), @"%@ %lu", key, level);
            let isAtPlayer = CGRectContainsRect([self.host.slot placeForWidth:[self.host.device widthForLarge:YES]], badge);
            let form = self.player.state.form;
            [self escape];
            XCTAssertEqual(self.player.state.form != form, isAtPlayer, @"%@ %lu", key, level);
            let isShelfOpen = self.state.openPage != LWShelfPageNone || self.state.openBook;
            XCTAssertEqual(isShelfOpen, level == 0, @"%@ %lu", key, level);
        }
    }
}

// MARK: - The player

- (void)testCommandPAndTheSpaceBar {
    [self command:@"p"];
    [self listen];
    [self command:@"p"];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormLarge);
    [self command:@"p"];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
    [self press:@" " with:0];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    // Whoever walked to a spine by keyboard presses it.
    [self.stage.window makeFirstResponder:self.shelf];
    [self press:Arrow(NSRightArrowFunctionKey) with:0];
    [self press:@" " with:0];
    XCTAssertEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqual(self.state.openPage, LWShelfPageToday);
}

- (void)testShiftCommandAOpensTheSpeakersAndClosesThem {
    let speakers = NSEventModifierFlagShift | NSEventModifierFlagCommand;
    [self.stage press:@"A" modifiers:speakers];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormHidden);
    [self listen];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
    [self.stage press:@"A" modifiers:speakers];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormLarge, @"The small one has no place for them");
    XCTAssertTrue(self.player.state.showsSpeakers);
    [self.stage press:@"A" modifiers:speakers];
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormLarge);
    XCTAssertFalse(self.player.state.showsSpeakers);
}

- (void)testAHeldKeyCountsOnce {
    [self listen];
    let held = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0
                            windowNumber:self.stage.window.windowNumber context:nil characters:@"p" charactersIgnoringModifiers:@"p" isARepeat:YES keyCode:0];
    XCTAssertTrue([self.stage.window performKeyEquivalent:held]);
    XCTAssertEqual(self.player.state.form, LWShelfPlayerFormSmall);
}

// MARK: - The menu bar

- (NSArray<NSMenuItem *> *)itemsOf:(NSMenu *)menu {
    let items = [NSMutableArray<NSMenuItem *> new];
    for (NSMenuItem *item in menu.itemArray) {
        [items addObject:item];
        if (item.submenu) [items addObjectsFromArray:[self itemsOf:item.submenu]];
    }
    return items;
}

- (NSMenu *)takeMenu {
    // Only the commands matter here. LWShelfInterfaceTests looks at the whole app.
    if (!self.host) [self listen];
    let owner = [LWShelfMenuOwner new];
    owner.commands = self.stage.commands;
    owner.host = self.host;
    LWShelfInterface *shelf = (LWShelfInterface *)owner;
    [NSApp populateMainMenuForShelf:shelf];
    return NSApp.mainMenu;
}

- (NSMenuItem *)itemWithKey:(NSString *)key in:(NSMenu *)menu {
    for (NSMenuItem *item in [self itemsOf:menu]) {
        if (!item.isHidden && [item.keyEquivalent isEqualToString:key] && item.keyEquivalentModifierMask == NSEventModifierFlagCommand) return item;
    }
    return nil;
}

- (void)testEveryShortcutStandsInTheMenuBarAndNoneTwice {
    let menu = [self takeMenu];
    for (NSNumber *place in @[@(LWShortcutPlaceShelf), @(LWShortcutPlaceSections)]) {
        if (place.integerValue == LWShortcutPlaceSections) [self command:@","];
        [self.stage.commands refreshMenu];
        let seen = [NSMutableSet<NSString *> new];
        for (NSMenuItem *item in [self itemsOf:menu]) {
            if (item.isHidden || !item.keyEquivalent.length) continue;
            // A capital letter holds the shift key by itself.
            let name = [NSString stringWithFormat:@"%lu %@", item.keyEquivalentModifierMask, item.keyEquivalent];
            XCTAssertFalse([seen containsObject:name], @"%@ stands twice", name);
            [seen addObject:name];
        }
        for (LWShortcut *shortcut in LWShortcutMap.shelfMap.shortcuts) {
            let isHere = shortcut.place == LWShortcutPlaceEverywhere || shortcut.place == place.integerValue;
            let isBare = !shortcut.modifiers && shortcut.command != LWShortcutCommandToggleSound;
            if (!isHere || isBare) continue;
            let isFree = (shortcut.command == LWShortcutCommandOpenPodcast && shortcut.number != 4) || (shortcut.command == LWShortcutCommandOpenSection && shortcut.number > 6);
            let name = [NSString stringWithFormat:@"%lu %@", shortcut.modifiers, shortcut.key];
            XCTAssertEqual([seen containsObject:name], !isFree, @"%@", shortcut);
        }
    }
}

- (void)testTheMenuNamesThePodcastAndOpensIt {
    let menu = [self takeMenu];
    let item = [self itemWithKey:@"4" in:menu];
    XCTAssertEqualObjects(item.title, self.stage.example.podcasts[3].name);
    [item.menu update];
    [item.menu performActionForItemAtIndex:[item.menu indexOfItem:item]];
    [self.stage wait:0.25];
    XCTAssertEqualObjects(self.state.openBook.identifier, self.stage.example.digits[@4]);

    [self.stage.example.digits removeAllObjects];
    [self.stage.example announceChange];
    [self.stage.commands refreshMenu];
    XCTAssertNil([self itemWithKey:@"4" in:menu]);
}

- (void)testWithoutItsWindowOnlyWhatOpensIsOffered {
    let menu = [self takeMenu];
    [self.stage.window orderOut:nil];
    XCTAssertTrue([self.stage.commands validateMenuItem:[self itemWithKey:@"1" in:menu]]);
    XCTAssertFalse([self.stage.commands validateMenuItem:[self itemWithKey:Arrow(NSRightArrowFunctionKey) in:menu]]);
    [self.stage.commands openSettings];
    [self.stage wait:0.25];
    XCTAssertTrue(self.stage.window.isVisible);
    XCTAssertEqual(self.state.openPage, LWShelfPageSettings);
}

- (void)testASpaceOnItsWayIntoTheSearchDoesNotPause {
    [self listen];
    self.shelf.search(@"a");
    [self.stage press:@" " modifiers:0];
    [self.stage press:@"b" modifiers:0];
    [self.stage wait:0.4];
    XCTAssertNotEqual(self.player.state.sound, LWShelfPlayerSoundPaused);
    XCTAssertEqualObjects(((NSText *)self.stage.window.firstResponder).string, @"a b");
}

@end
