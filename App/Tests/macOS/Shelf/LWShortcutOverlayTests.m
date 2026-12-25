//
//  LWShortcutOverlayTests.m
//  The badges of the shortcuts: when they are seen and where they stand.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWAirPlaySpeakerSearch.h"
#import "LWPillButton.h"
#import "LWSettingsView.h"
#import "LWShelfCommands.h"
#import "LWShelfPlayer.h"
#import "LWShelfPlayerFace.h"
#import "LWShelfPlayerFixture.h"
#import "LWShelfPlayerView.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
#import "LWShelfStage.h"
#import "LWShortcutOverlay.h"
#import "LWSpineView.h"

@interface LWShortcutOverlayTests : XCTestCase
@property (nonatomic) LWShelfStage *stage;
@property (nonatomic) LWShelfPlayerView *playerView;
@property (nonatomic, readonly) LWShortcutOverlay *overlay;
/// The badges that are seen, each as its keys.
@property (nonatomic, readonly) NSArray<NSString *> *texts;
@end

@implementation LWShortcutOverlayTests

- (void)setUp { self.continueAfterFailure = YES; }

- (void)tearDown {
    [self.stage close];
    self.playerView = nil;
    self.stage = nil;
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:self.className];
}

- (void)openWithSize:(CGSize)size dark:(BOOL)isDark {
    [self.stage close];
    self.playerView = nil;
    let example = [LWShelfExample exampleWithSubscriptions:8 others:8];
    example.providesPages = YES;
    for (NSUInteger digit = 4; digit <= 7; digit++) example.digits[@(digit)] = example.podcasts[digit - 3].identifier;
    self.stage = [[LWShelfStage alloc] initWithSize:size example:example dark:isDark];
    self.stage.shelf.prefersNoMotion = YES;
    let settings = [[LWShelfSettings alloc] initWithDefaults:[[NSUserDefaults alloc] initWithSuiteName:self.className] system:LWSettingsSystem.new users:LWUserManager.sharedManager];
    [self.stage.shelf setContentProvider:^NSView *{ return [settings makeView]; } forPage:LWShelfPageSettings];
    // The real keyboard of this Mac has no part in the tests.
    self.overlay.isUndisturbed = ^BOOL(__unused NSTimeInterval duration) { return YES; };
}

- (void)open { [self openWithSize:CGSizeMake(1480, 900) dark:NO]; }

- (void)listen {
    let transport = LWQuietPlayer.new;
    let player = [[LWShelfPlayer alloc] initWithPlayer:transport clock:^{ return CACurrentMediaTime(); }];
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:1 browserFactory:^{ return LWQuietBrowser.new; }];
    let defaults = [[NSUserDefaults alloc] initWithSuiteName:self.className];
    let sound = [[LWShelfSound alloc] initWithPlayer:transport search:search defaults:defaults];
    self.playerView = [[LWShelfPlayerView alloc] initWithShelf:self.stage.shelf player:player sound:sound defaults:defaults];
    self.stage.commands.player = self.playerView;
    [transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
    [self.stage wait:0.4];
}

- (LWShortcutOverlay *)overlay { return self.stage.commands.overlay; }
- (NSArray<NSString *> *)texts { return [self.overlay.shown valueForKeyPath:@"shortcut.text"]; }

- (void)hold {
    [self.stage hold:NSEventModifierFlagCommand];
    [self.stage wait:0.9];
}

- (void)letGo {
    [self.stage hold:0];
    [self.stage wait:0.2];
}

- (CGRect)frameOf:(NSString *)text {
    for (LWShortcutSpot *spot in self.overlay.shown) if ([spot.shortcut.text isEqualToString:text]) return spot.frame;
    XCTFail(@"%@ is missing", text);
    return CGRectNull;
}

- (CGRect)placeOf:(NSView *)view { return [view convertRect:view.bounds toView:self.stage.shelf]; }

// MARK: - When

- (void)testTheyWaitForTheCommandKeyAloneAndGoWithIt {
    [self open];
    [self.stage hold:NSEventModifierFlagCommand];
    [self.stage wait:0.35];
    XCTAssertEqual(self.overlay.shown.count, 0U);
    [self.stage wait:0.3];
    XCTAssertGreaterThan(self.overlay.shown.count, 0U);
    [self.stage hold:0];
    XCTAssertEqual(self.overlay.shown.count, 0U);
    [self.stage wait:0.3];
    XCTAssertEqual(self.stage.shelf.badges.sublayers.count, 0U);

    [self.stage hold:NSEventModifierFlagCommand | NSEventModifierFlagShift];
    [self.stage wait:0.7];
    XCTAssertEqual(self.overlay.shown.count, 0U);
}

- (void)testAnyKeyEndsThemAndTheyReturnOnlyLater {
    [self open];
    for (NSString *key in @[@"c", @"1"]) {
        [self hold];
        XCTAssertGreaterThan(self.overlay.shown.count, 0U);
        [self.stage press:key modifiers:NSEventModifierFlagCommand];
        XCTAssertEqual(self.overlay.shown.count, 0U, @"%@", key);
        [self.stage wait:0.6];
        XCTAssertEqual(self.overlay.shown.count, 0U, @"%@", key);
        [self.stage wait:0.6];
        XCTAssertGreaterThan(self.overlay.shown.count, 0U, @"%@", key);
        [self letGo];
    }
}

- (void)testAQuickShortcutShowsNone {
    [self open];
    [self.stage hold:NSEventModifierFlagCommand];
    [self.stage wait:0.2];
    [self.stage press:@"c" modifiers:NSEventModifierFlagCommand];
    [self.stage wait:0.5];
    XCTAssertEqual(self.overlay.shown.count, 0U);
}

- (void)testLosingTheKeyboardEndsThem {
    [self open];
    let center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[NSWindowDidResignKeyNotification, NSApplicationDidResignActiveNotification]) {
        [self hold];
        XCTAssertGreaterThan(self.overlay.shown.count, 0U);
        [center postNotificationName:name object:[name isEqualToString:NSWindowDidResignKeyNotification] ? self.stage.window : NSApp];
        XCTAssertEqual(self.overlay.shown.count, 0U, @"%@", name);
        [self.stage wait:0.7];
        XCTAssertEqual(self.overlay.shown.count, 0U, @"%@", name);
        [self letGo];
    }
}

/// The switcher of macOS takes its keys without telling the window.
- (void)testAKeyOnlyTheSystemSawKeepsThemAway {
    [self open];
    __block BOOL isUndisturbed = NO;
    self.overlay.isUndisturbed = ^BOOL(__unused NSTimeInterval duration) { return isUndisturbed; };
    [self hold];
    XCTAssertEqual(self.overlay.shown.count, 0U);
    [self letGo];
    isUndisturbed = YES;
    [self hold];
    XCTAssertGreaterThan(self.overlay.shown.count, 0U);
    isUndisturbed = NO;
    [self.stage wait:0.1];
    XCTAssertEqual(self.overlay.shown.count, 0U);
}

- (void)testReducedMotionOnlyFadesAndContrastDrawsAnEdge {
    [self open];
    for (NSNumber *isSet in @[@NO, @YES]) {
        self.overlay.prefersNoMotion = self.overlay.needsContrast = isSet.boolValue;
        [self.stage hold:NSEventModifierFlagCommand];
        [self.stage wait:0.55];
        CALayer *badge = self.stage.shelf.badges.sublayers.firstObject;
        XCTAssertNotNil(badge);
        XCTAssertEqual([badge.animationKeys containsObject:@"grow"], !isSet.boolValue);
        XCTAssertEqual(CGColorGetAlpha(badge.borderColor) == 1, isSet.boolValue);
        [self letGo];
        [self.stage wait:0.2];
    }
}

// MARK: - What

- (void)testOnlyWhatChangesSomethingIsShown {
    [self open];
    [self hold];
    let atFirst = self.texts;
    for (NSString *text in @[@"⌘1", @"⌘2", @"⌘3", @"⌘F", @"⌘,", @"⌘4", @"⌘5", @"⌘6", @"⌘7"]) XCTAssertTrue([atFirst containsObject:text], @"%@", text);
    for (NSString *text in @[@"⌘8", @"⌘9", @"⌘P", @"⌘→", @"⌘←", @"Esc"]) XCTAssertFalse([atFirst containsObject:text], @"%@", text);
    [self letGo];

    [self.stage.shelf togglePage:LWShelfPageAllPodcasts];
    [self hold];
    XCTAssertFalse([self.texts containsObject:@"⌘2"]);
    XCTAssertTrue([self.texts containsObject:@"⌘1"]);
    [self letGo];

    [self.stage.shelf togglePage:LWShelfPageSettings];
    [self hold];
    let settings = (LWSettingsView *)self.stage.shelf.openContent;
    XCTAssertFalse([self.texts containsObject:@"⌘,"]);
    for (NSUInteger i = 0; i < settings.spines.count; i++) {
        let text = [NSString stringWithFormat:@"⌘%lu", i + 1];
        XCTAssertEqual([self.texts containsObject:text], i != settings.openIndex, @"%@", text);
    }
}

// MARK: - Where

/// No badge touches another one, all are inside of the window, and those on spines stand in the free room of theirs.
- (void)checkPlacesOf:(NSString *)scene {
    let spots = self.overlay.shown;
    let bounds = self.stage.shelf.bounds;
    XCTAssertGreaterThan(spots.count, 0U, @"%@", scene);
    for (NSUInteger i = 0; i < spots.count; i++) {
        XCTAssertTrue(CGRectContainsRect(bounds, spots[i].frame), @"%@: %@", scene, spots[i].shortcut.text);
        for (NSUInteger k = i + 1; k < spots.count; k++) {
            XCTAssertFalse(CGRectIntersectsRect(spots[i].frame, spots[k].frame), @"%@: %@ and %@", scene, spots[i].shortcut.text, spots[k].shortcut.text);
        }
    }
}

- (void)checkDigitsOf:(NSString *)scene {
    // Digits mean the sections there.
    if (self.stage.shelf.state.openPage == LWShelfPageSettings) return;

    for (NSNumber *digit in self.stage.example.digits) {
        let spine = [self.stage spineOf:self.stage.example.digits[digit]];
        let text = [NSString stringWithFormat:@"⌘%@", digit];
        if (![self.texts containsObject:text]) continue;
        let room = [spine convertRect:spine.freeRoom toView:self.stage.shelf];
        XCTAssertTrue(CGRectContainsRect(CGRectInset(room, -1, -1), [self frameOf:text]), @"%@: %@", scene, text);
    }
}

- (void)testEveryBadgeStandsAtItsTarget {
    let keeps = NSProcessInfo.processInfo.environment[@"SHELF_PICTURES"] != nil;
    let sizes = @[@(CGSizeMake(1480, 900)), @(CGSizeMake(1080, 680))];
    for (NSValue *size in sizes) for (NSNumber *isDark in keeps ? @[@NO, @YES] : @[@NO]) {
        [self openWithSize:size.sizeValue dark:isDark.boolValue];
        let shelf = self.stage.shelf;
        let suffix = [NSString stringWithFormat:@"%.0f-%@", size.sizeValue.width, isDark.boolValue ? @"dark" : @"light"];
        void (^look)(NSString *) = ^(NSString *name) {
            [self.stage wait:0.4];
            [self hold];
            let scene = [NSString stringWithFormat:@"badges-%@-%@", name, suffix];
            [self checkPlacesOf:scene];
            [self checkDigitsOf:scene];
            if (keeps) [self.stage keep:scene];
        };

        look(@"shelf");
        for (NSNumber *digit in self.stage.example.digits) {
            let text = [NSString stringWithFormat:@"⌘%@", digit];
            XCTAssertTrue([self.texts containsObject:text], @"%@ %@", suffix, text);
        }
        [self letGo];

        [shelf toggleBook:self.stage.example.podcasts[2].identifier];
        look(@"book");
        XCTAssertTrue([self.texts containsObject:@"Esc"], @"%@", self.texts);
        [self letGo];

        [shelf togglePage:LWShelfPageToday];
        look(@"today");
        [self letGo];
        [shelf togglePage:LWShelfPageSettings];
        look(@"settings");
        [self letGo];
        [shelf close];

        [self listen];
        look(@"player");
        let small = self.playerView.small;
        XCTAssertGreaterThanOrEqual(CGRectGetMinY([self frameOf:@"⌘P"]), CGRectGetMaxY([self placeOf:small.cover]));
        XCTAssertEqualWithAccuracy(CGRectGetMidX([self frameOf:@"⌘P"]), CGRectGetMidX([self placeOf:small.cover]), 1);
        [self letGo];

        [self.playerView togglePlayerSize:nil];
        look(@"large");
        XCTAssertTrue(CGRectContainsRect([self placeOf:self.playerView], [self frameOf:@"⌘P"]));
        XCTAssertLessThanOrEqual(CGRectGetMaxY([self frameOf:@"⌘P"]), CGRectGetMinY([self placeOf:self.playerView.large.cover]));
        [self letGo];
    }
}

/// A name of any length ends before the place of the badge.
- (void)testALongNameLeavesRoomForTheDigit {
    [self open];
    let podcast = self.stage.example.podcasts[1];
    [podcast setValue:@"Eine Sendung mit einem Namen, der länger ist als jeder Buchrücken hoch sein kann und deshalb gekürzt wird" forKey:@"name"];
    [self.stage.example announceChange];
    [self.stage wait:0.8];
    [self hold];
    XCTAssertTrue([self.texts containsObject:@"⌘4"]);
    [self checkDigitsOf:@"long"];
}

@end
