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
#import "LWShelfPlayerFixture.h"
#import "LWPlayerHost.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
#import "LWShelfStage.h"
#import "LWShortcutOverlay.h"
#import "LWSpineView.h"
#import "XCTestCase+Playable.h"

@interface LWShortcutOverlayTests : XCTestCase
@property (nonatomic) LWShelfStage *stage;
@property (nonatomic) LWPlayerHost *host;
@property (nonatomic, readonly) LWShortcutOverlay *overlay;
/// The badges that are seen, each as its keys.
@property (nonatomic, readonly) NSArray<NSString *> *texts;
@end

@implementation LWShortcutOverlayTests

- (void)setUp { self.continueAfterFailure = YES; }

- (void)tearDown {
    [self.stage close];
    self.host = nil;
    self.stage = nil;
    [NSUserDefaults.standardUserDefaults removePersistentDomainForName:self.className];
}

- (void)openWithSize:(CGSize)size dark:(BOOL)isDark {
    [self.stage close];
    self.host = nil;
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
    self.host = [[LWPlayerHost alloc] initWithPlayer:player sound:sound defaults:defaults];
    [self.host enterShelf:self.stage.shelf];
    self.stage.commands.player = self.host;
    [transport setupPlayerWithChannel:LWQuietPodcast(@"Freak Show")];
    [self.stage wait:0.4];
}

/// A part of the player, in points of the shelf from the top left.
- (CGRect)placeOfPart:(LWDevicePart)part {
    let device = self.host.device;
    var area = [device areaOfPart:part];
    area.origin.y = NSHeight(device.bounds) - CGRectGetMaxY(area);
    return [self.stage.shelf convertRect:area fromView:device];
}

- (CGRect)coverPlace { return [self placeOfPart:LWDevicePartCover]; }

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

- (void)testAClickEndsThemLikeAKey {
    [self open];
    [self hold];
    XCTAssertGreaterThan(self.overlay.shown.count, 0U);
    [self.stage.window sendEvent:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(-50, -50) modifierFlags:NSEventModifierFlagCommand timestamp:0
                                                windowNumber:self.stage.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
    XCTAssertEqual(self.overlay.shown.count, 0U);
    [self.stage wait:0.6];
    XCTAssertEqual(self.overlay.shown.count, 0U);
    [self.stage wait:0.6];
    XCTAssertGreaterThan(self.overlay.shown.count, 0U);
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

- (void)testMoreContrastChangesTheBadgesThatAreSeen {
    [self open];
    [self hold];
    NSArray<CALayer *> *badges = [self.stage.shelf.badges.sublayers copy];
    NSArray<NSNumber *> *parts = [badges valueForKeyPath:@"sublayers.@count"];
    XCTAssertLessThan(CGColorGetAlpha(badges.firstObject.borderColor), 1);
    [self increaseContrast:YES];
    [self.stage wait:0.1];
    XCTAssertEqualObjects(self.stage.shelf.badges.sublayers, badges);
    for (CALayer *badge in badges) {
        XCTAssertEqual(CGColorGetAlpha(badge.borderColor), 1);
        XCTAssertEqual(badge.opacity, 1);
    }
    XCTAssertEqualObjects([badges valueForKeyPath:@"sublayers.@count"], parts);
}

- (void)testAnotherDisplayPaintsTheBadgesAgain {
    let layer = CALayer.layer;
    layer.contentsScale = 1;
    let shortcut = [LWShortcutMap.shelfMap shortcutForCommand:LWShortcutCommandTogglePlayer number:0];
    let spot = [[LWShortcutSpot alloc] initWithShortcut:shortcut frame:CGRectMake(10, 10, 40, 22) upright:NO];
    let overlay = [[LWShortcutOverlay alloc] initWithLayer:layer spots:^{ return @[spot]; }];
    overlay.isUndisturbed = ^BOOL(__unused NSTimeInterval duration) { return YES; };
    [self open];
    [overlay modifiersDidChange:[NSEvent keyEventWithType:NSEventTypeFlagsChanged location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0 windowNumber:0
                                                  context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:NO keyCode:55]];
    [self.stage wait:0.6];
    XCTAssertEqual(layer.sublayers.firstObject.sublayers.firstObject.contentsScale, 1);
    layer.contentsScale = 2;
    [self.stage wait:0.1];
    XCTAssertEqual(layer.sublayers.firstObject.sublayers.firstObject.contentsScale, 2);
    XCTAssertEqual(layer.sublayers.firstObject.sublayers.count, 1U);
    [overlay modifiersDidChange:nil];
}

- (void)testTheyLookLikeTheBlueprint {
    [self open];
    [self hold];
    CALayer *badge = self.stage.shelf.badges.sublayers.firstObject;
    XCTAssertEqual(badge.cornerRadius, 8);
    XCTAssertTrue(CGSizeEqualToSize(badge.shadowOffset, CGSizeMake(0, 3)));
    // A blur is told by its whole width, and the radius of a layer is half of it.
    XCTAssertEqual(badge.shadowRadius, 5);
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
        XCTAssertGreaterThanOrEqual(CGRectGetMinY([self frameOf:@"⌘P"]), CGRectGetMaxY([self coverPlace]));
        XCTAssertEqualWithAccuracy(CGRectGetMidX([self frameOf:@"⌘P"]), CGRectGetMidX([self coverPlace]), 1);
        XCTAssertGreaterThan(CGRectGetMinY([self frameOf:@"⇧⌘A"]), CGRectGetMaxY([self frameOf:@"⌘P"]));
        XCTAssertEqualWithAccuracy(CGRectGetMidX([self frameOf:@"⇧⌘A"]), CGRectGetMidX([self coverPlace]), 1);
        [self letGo];

        [self.host togglePlayerSize:nil];
        look(@"large");
        XCTAssertTrue(CGRectContainsRect([self coverPlace], [self frameOf:@"⌘P"]));
        let key = [self placeOfPart:LWDevicePartAirPlay];
        XCTAssertEqualWithAccuracy(CGRectGetMidX([self frameOf:@"⇧⌘A"]), CGRectGetMidX(key), 1);
        XCTAssertEqualWithAccuracy(CGRectGetMidY([self frameOf:@"⇧⌘A"]), CGRectGetMaxY(key), 1);
        [self letGo];
    }
}

/// Whilst the shelf moves, a badge is either exactly at its target or not there.
- (void)testNoBadgeTrailsItsTarget {
    [self open];
    self.stage.shelf.prefersNoMotion = NO;
    // A book whose broadcast has just ended would stay until the next click.
    let first = self.stage.example.podcasts[0];
    first.broadcast = LWShelfBroadcastNone;
    [self.stage.example announceChange];
    [self.stage clickAt:self.stage.freePoint];
    [self.stage wait:0.8];
    [self hold];
    let digits = self.stage.example.digits;
    // The first book has no digit. It leaves, so the others of its group move up.
    first.subscribed = NO;
    let start = NSMinX([self.stage spineOf:digits[@4]].frame);
    [self.stage.example announceChange];

    // Right after Core Animation has handed over a frame, so what is compared is what is seen together.
    __block var worst = 0.0;
    __block var frames = 0, unlike = 0;
    __block var wasAway = NO;
    let observer = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeWaiting, true, 3000000, ^(CFRunLoopObserverRef o, CFRunLoopActivity activity) {
        frames++;
        if (self.stage.shelf.badges.sublayers.count != self.overlay.shown.count) unlike++;
        wasAway |= ![self.texts containsObject:@"⌘4"];
        for (LWShortcutSpot *spot in self.overlay.shown) {
            if (spot.shortcut.command != LWShortcutCommandOpenPodcast) continue;
            let layer = [self.stage spineOf:digits[@(spot.shortcut.number)]].layer;
            let seen = layer.presentationLayer ?: layer;
            let angle = [[seen valueForKeyPath:@"transform.rotation.z"] doubleValue];
            let middle = seen.position.x + layer.bounds.size.width / 2 / cos(angle) - (CGRectGetMidY(spot.frame) - seen.position.y) * tan(angle);
            worst = MAX(worst, fabs(CGRectGetMidX(spot.frame) - middle));
        }
    });
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
    [self.stage wait:1.5];
    XCTAssertTrue([self.stage waitFor:^BOOL { return [self.texts containsObject:@"⌘4"]; }]);
    CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, kCFRunLoopCommonModes);
    CFRelease(observer);
    XCTAssertGreaterThan(frames, 30);
    XCTAssertEqual(unlike, 0, @"None fades beside its target");
    XCTAssertGreaterThan(fabs(NSMinX([self.stage spineOf:digits[@4]].frame) - start), 20, @"The change has to move the shelf");
    XCTAssertLessThanOrEqual(worst, 0.5);
    XCTAssertTrue(wasAway);
    [self checkPlacesOf:@"moved"];
    [self checkDigitsOf:@"moved"];
}

/// In a row that does not fit, badges go along with their books, and what is scrolled away has none.
- (void)testBadgesFollowAScrolledRow {
    let example = [LWShelfExample exampleWithSubscriptions:20];
    for (NSUInteger digit = 4; digit <= 9; digit++) example.digits[@(digit)] = example.podcasts[(digit - 4) * 3 + 4].identifier;
    [self.stage close];
    self.stage = [[LWShelfStage alloc] initWithSize:CGSizeMake(1080, 680) example:example dark:NO];
    self.stage.shelf.prefersNoMotion = NO;
    self.overlay.isUndisturbed = ^BOOL(__unused NSTimeInterval duration) { return YES; };
    let row = self.stage.row;
    XCTAssertGreaterThan(row.overflow, 0);
    [self hold];
    for (NSNumber *isLast in @[@YES, @NO]) {
        let books = self.stage.bookSpines;
        [row showBook:(isLast.boolValue ? books.lastObject : books.firstObject).podcast.identifier animated:YES];
        [self.stage wait:1];
        var count = 0;
        for (NSNumber *digit in example.digits) {
            let spine = [self.stage spineOf:example.digits[digit]];
            let text = [NSString stringWithFormat:@"⌘%@", digit];
            if (!CGRectContainsRect(CGRectInset(row.room, 0, -1), spine.place)) {
                if (!CGRectIntersectsRect(row.room, spine.place)) XCTAssertFalse([self.texts containsObject:text], @"%@", text);
                continue;
            }
            XCTAssertEqualWithAccuracy(CGRectGetMidX([self frameOf:text]), CGRectGetMidX(spine.place), 0.5);
            count++;
        }
        XCTAssertGreaterThan(count, 2);
    }
}

/// The place for a digit takes nothing from the time of a broadcast, also in a low window.
- (void)testADigitDoesNotShortenTheTimeOfABroadcast {
    [self openWithSize:CGSizeMake(1080, 680) dark:NO];
    let example = self.stage.example;
    let podcast = example.podcasts[1];
    [podcast setValue:@"Freak Show" forKey:@"name"];
    podcast.broadcast = LWShelfBroadcastLive;
    podcast.liveSince = [NSDate dateWithTimeIntervalSinceNow:-72 * 60 - 5];
    let digits = [example.digits copy];
    let pictures = [NSMutableArray<NSData *> new];
    for (NSNumber *hasDigits in @[@NO, @YES]) {
        [example.digits removeAllObjects];
        if (hasDigits.boolValue) [example.digits addEntriesFromDictionary:digits];
        [example announceChange];
        [self.stage wait:0.8];
        let picture = (__bridge CGImageRef)[self.stage spineOf:podcast.identifier].picture;
        [pictures addObject:CFBridgingRelease(CGDataProviderCopyData(CGImageGetDataProvider(picture)))];
    }
    XCTAssertEqualObjects(pictures.firstObject, pictures.lastObject);
    [self hold];
    XCTAssertTrue([self.texts containsObject:@"⌘4"]);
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
