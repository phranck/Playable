//
//  LWShelfControlTests.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Carbon/Carbon.h>
#import <QuartzCore/QuartzCore.h>
#import <XCTest/XCTest.h>
#import "LWChoiceControl.h"
#import "LWLevelControl.h"
#import "LWMarkedLabel.h"
#import "LWPillButton.h"
#import "LWShelfLettering.h"
#import "LWShelfWindow.h"
#import "LWSwitchControl.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

/// Pixels per point of the pictures here.
static const NSInteger kScale = 2;

/// A flipped ground like that of a sheet.
@interface LWControlGround : NSView
@end

@implementation LWControlGround
- (BOOL)isFlipped { return YES; }
@end

/// A switch in front of somebody who does not want things to move, or who does.
@interface LWTestSwitch : LWSwitchControl
@property (nonatomic) BOOL standsStill;
@end

@implementation LWTestSwitch
- (BOOL)prefersNoMotion { return self.standsStill; }
@end

/// A window on a screen of any scale.
@interface LWScaledWindow : NSWindow
@property (nonatomic) CGFloat scale;
@end

@implementation LWScaledWindow
- (CGFloat)backingScaleFactor { return self.scale; }
@end

@interface LWShelfControlTests : XCTestCase
@property (nonatomic, strong) LWShelfWindow *window;
@property (nonatomic, strong) NSView *ground;
@end

@implementation LWShelfControlTests

- (void)setUp {
    self.ground = [[LWControlGround alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"NSWindow Frame ControlTests"];
    self.window = [[LWShelfWindow alloc] initWithShelf:self.ground autosaveName:@"ControlTests"];
    self.window.frameAutosaveName = @"";
}

- (void)tearDown {
    [self.window close];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"NSWindow Frame ControlTests"];
}

// MARK: - Helpers

- (void)press:(unichar)key code:(unsigned short)code flags:(NSEventModifierFlags)flags {
    let text = [NSString stringWithCharacters:&key length:1];
    let event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0
                             windowNumber:self.window.windowNumber context:nil characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
    [self.window sendEvent:event];
}

- (void)pressArrow:(unichar)key { [self press:key code:0xFF flags:0]; }

- (NSEvent *)event:(NSEventType)type atX:(CGFloat)x in:(NSView *)view {
    return [NSEvent mouseEventWithType:type location:[view convertPoint:NSMakePoint(x, NSMidY(view.bounds)) toView:nil] modifierFlags:0 timestamp:0
                          windowNumber:self.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
}

- (NSBitmapImageRep *)pictureOf:(NSView *)view dark:(BOOL)isDark { return [self pictureOf:view dark:isDark scale:kScale]; }

- (NSBitmapImageRep *)pictureOf:(NSView *)view dark:(BOOL)isDark scale:(NSInteger)scale {
    view.appearance = [NSAppearance appearanceNamed:isDark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    let size = view.bounds.size;
    let map = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(NSInteger)size.width * scale pixelsHigh:(NSInteger)size.height * scale
                                                   bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                  colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    map.size = size;
    [view cacheDisplayInRect:view.bounds toBitmapImageRep:map];
    return map;
}

/// The rectangle of everything that is much more opaque than the pale ground, in pixels from the upper left corner.
- (CGRect)inkIn:(NSBitmapImageRep *)map { return [self inkIn:map above:map.pixelsHigh]; }

/// The same without the lines from `bottom` on.
- (CGRect)inkIn:(NSBitmapImageRep *)map above:(NSInteger)bottom {
    var ink = CGRectNull;
    for (NSInteger y = 0; y < bottom; y++) for (NSInteger x = 0; x < map.pixelsWide; x++) {
        if ([map colorAtX:x y:y].alphaComponent > 0.4) ink = CGRectUnion(ink, CGRectMake(x, y, 1, 1));
    }
    return ink;
}

- (void)assertInkOf:(NSView *)view isCenteredWithin:(CGFloat)pixels {
    let map = [self pictureOf:view dark:NO];
    let ink = [self inkIn:map];
    XCTAssertFalse(CGRectIsNull(ink));
    XCTAssertEqualWithAccuracy(CGRectGetMidX(ink), map.pixelsWide / 2.0, pixels);
    XCTAssertEqualWithAccuracy(CGRectGetMidY(ink), map.pixelsHigh / 2.0, pixels);
}

- (NSImage *)square:(CGFloat)edge {
    return [NSImage imageWithSize:NSMakeSize(edge, edge) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.redColor setFill];
        NSRectFill(rect);
        return YES;
    }];
}

// MARK: - Pill

- (void)testLetteringAndSignsStandInTheMiddle {
    for (NSNumber *height in @[@(LWPillHeight), @(LWPillHeightLarge)]) {
        for (NSString *title in @[@"HEH", @"I", @"LIVE", @"TON", @"15"]) {
            [self assertInkOf:[[LWPillButton alloc] initWithTitle:title height:height.doubleValue] isCenteredWithin:1];
        }
        let sign = [[LWPillButton alloc] initWithTitle:@"" height:height.doubleValue];
        sign.icon = [self square:16];
        XCTAssertEqualObjects(@(sign.intrinsicContentSize.width), height);
        [self assertInkOf:sign isCenteredWithin:0.5];

        let both = [[LWPillButton alloc] initWithTitle:@"HEH" height:height.doubleValue];
        both.icon = [self square:16];
        both.frameSize = both.intrinsicContentSize;
        [self assertInkOf:both isCenteredWithin:1];
    }
}

/// Many symbols do not stand in the middle of their image, so only what is seen of them counts.
- (void)testRealSymbolsStandInTheMiddle {
    let names = @[@"play.fill", @"square.and.arrow.up", @"plus", @"checkmark"];
    for (NSNumber *scale in @[@1, @2]) for (NSNumber *height in @[@(LWPillHeight), @(LWPillHeightLarge)]) for (NSString *name in names) {
        let size = [NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightSemibold];
        let icon = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:size];
        for (NSString *title in @[@"", @"HEH"]) {
            let pill = [[LWPillButton alloc] initWithTitle:title height:height.doubleValue];
            pill.icon = icon;
            pill.frameSize = pill.intrinsicContentSize;
            let map = [self pictureOf:pill dark:NO scale:scale.integerValue];
            let ink = [self inkIn:map];
            let what = [NSString stringWithFormat:@"%@ %@ in %@ at %@x", name, title, height, scale];
            XCTAssertEqualWithAccuracy(CGRectGetMidX(ink), map.pixelsWide / 2.0, 0.5, @"%@", what);
            if (!title.length) XCTAssertEqualWithAccuracy(CGRectGetMidY(ink), map.pixelsHigh / 2.0, 0.5, @"%@", what);
        }
    }
}

- (void)testATooNarrowPillShortensItsTitle {
    let pill = [[LWPillButton alloc] initWithTitle:@"Notifications from everybody" height:LWPillHeight];
    pill.frameSize = NSMakeSize(100, LWPillHeight);
    let ink = [self inkIn:[self pictureOf:pill dark:NO]];
    XCTAssertGreaterThanOrEqual(CGRectGetMinX(ink), 10.0 * kScale);
    XCTAssertLessThanOrEqual(CGRectGetMaxX(ink), 90.0 * kScale);
}

- (void)testAPillKeepsItsWidthWhenItIsChosen {
    let pill = [[LWPillButton alloc] initWithTitle:@"Wie der Mac" height:LWPillHeight];
    pill.weight = NSFontWeightRegular;
    let width = pill.intrinsicContentSize.width;
    pill.chosen = YES;
    XCTAssertEqual(pill.intrinsicContentSize.width, width);
}

- (void)testTheColorsFollowTheAppearance {
    let pill = [[LWPillButton alloc] initWithTitle:@"H" height:LWPillHeight];
    pill.chosen = YES;
    let light = [[self pictureOf:pill dark:NO] colorAtX:LWPillHeight y:6];
    let dark = [[self pictureOf:pill dark:YES] colorAtX:LWPillHeight y:6];
    XCTAssertLessThan(light.brightnessComponent, 0.2);
    XCTAssertGreaterThan(dark.brightnessComponent, 0.9);
}

- (void)testADisabledPillDoesNothing {
    let pill = [[LWPillButton alloc] initWithTitle:@"Sign In" height:LWPillHeight];
    __block var presses = 0;
    pill.action = ^{ presses++; };
    [self.ground addSubview:pill];
    XCTAssertTrue([pill accessibilityPerformPress]);
    pill.enabled = NO;
    XCTAssertFalse([pill accessibilityPerformPress]);
    [pill mouseDown:[self event:NSEventTypeLeftMouseDown atX:10 in:pill]];
    [pill mouseUp:[self event:NSEventTypeLeftMouseUp atX:10 in:pill]];
    XCTAssertEqual(presses, 1);
    XCTAssertFalse(pill.acceptsFirstResponder);
    XCTAssertFalse(pill.isAccessibilityEnabled);
}

// MARK: - Choice

- (LWChoiceControl *)choice {
    let choice = [[LWChoiceControl alloc] initWithName:@"Appearance" options:@[@"Like the Mac", @"Light", @"Dark"]];
    [self.ground addSubview:choice];
    return choice;
}

- (void)testAChoiceIsMadeByPointerKeyboardAndVoiceOver {
    let choice = [self choice];
    let chosen = [NSMutableArray<NSNumber *> new];
    choice.choose = ^(NSInteger index) { [chosen addObject:@(index)]; };
    choice.chosenIndex = 1;
    XCTAssertEqualObjects(chosen, @[]);

    NSArray<LWPillButton *> *pills = (id)choice.subviews;
    [pills[2] mouseDown:[self event:NSEventTypeLeftMouseDown atX:10 in:pills[2]]];
    [pills[2] mouseUp:[self event:NSEventTypeLeftMouseUp atX:10 in:pills[2]]];
    XCTAssertEqual(choice.chosenIndex, 2);

    [self.window makeFirstResponder:pills[0]];
    [self pressArrow:NSRightArrowFunctionKey];
    XCTAssertEqual(self.window.firstResponder, pills[1]);
    XCTAssertEqual(choice.chosenIndex, 2);
    [self press:' ' code:kVK_Space flags:0];
    [self pressArrow:NSLeftArrowFunctionKey];
    [self pressArrow:NSLeftArrowFunctionKey];
    XCTAssertEqual(self.window.firstResponder, pills[0]);

    XCTAssertTrue([pills[0] accessibilityPerformPress]);
    XCTAssertTrue([pills[0] accessibilityPerformPress]);
    // The last press hit the word that was chosen already.
    XCTAssertEqualObjects(chosen, (@[@2, @1, @0, @0]));
}

/// Two signs with a line below the chosen one, as beside the orders in Browse.
- (void)testAChoiceShowsSignsInsteadOfItsWords {
    let choice = [[LWChoiceControl alloc] initWithName:@"View" options:@[@"List", @"Grid"]];
    choice.underlined = YES;
    let words = choice.intrinsicContentSize;
    let size = [NSImageSymbolConfiguration configurationWithPointSize:15 weight:NSFontWeightMedium];
    let icons = [NSMutableArray<NSImage *> new];
    for (NSString *name in @[@"list.bullet", @"square.grid.2x2"]) {
        [icons addObject:[[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:size]];
    }
    choice.icons = icons;
    choice.chosenIndex = 1;
    XCTAssertEqual(choice.intrinsicContentSize.height, words.height, @"It stands in one row with words");
    XCTAssertEqualObjects([choice.subviews valueForKey:@"accessibilityLabel"], (@[@"List", @"Grid"]));
    XCTAssertEqualObjects([choice.subviews valueForKey:@"toolTip"], (@[@"List", @"Grid"]));

    for (LWPillButton *pill in choice.subviews) {
        XCTAssertGreaterThanOrEqual(NSWidth(pill.frame), 28);
        XCTAssertGreaterThanOrEqual(NSHeight(pill.frame), 28);
        let map = [self pictureOf:pill dark:NO];
        let line = pill.isChosen ? 2 * kScale : 0;
        // Without the line at the lower edge, the sign has as much room above as below.
        let ink = [self inkIn:map above:map.pixelsHigh - line];
        XCTAssertEqualWithAccuracy(CGRectGetMidX(ink), map.pixelsWide / 2.0, 1);
        XCTAssertEqualWithAccuracy(CGRectGetMidY(ink), (map.pixelsHigh - 2 * kScale) / 2.0, 1);
    }
}

- (void)testVoiceOverFindsAGroupOfRadioButtons {
    let choice = [self choice];
    choice.chosenIndex = 1;
    XCTAssertEqualObjects(choice.accessibilityRole, NSAccessibilityRadioGroupRole);
    XCTAssertEqualObjects(choice.accessibilityLabel, @"Appearance");
    XCTAssertEqualObjects([choice.subviews valueForKey:@"accessibilityRole"], (@[NSAccessibilityRadioButtonRole, NSAccessibilityRadioButtonRole, NSAccessibilityRadioButtonRole]));
    XCTAssertEqualObjects([choice.subviews valueForKey:@"accessibilityValue"], (@[@NO, @YES, @NO]));
    XCTAssertEqualObjects([choice.subviews valueForKey:@"accessibilityLabel"], (@[@"Like the Mac", @"Light", @"Dark"]));
}

- (void)testAChoiceWrapsWhereTheWidthEnds {
    let choice = [self choice];
    let wide = choice.intrinsicContentSize.width;
    XCTAssertEqual([choice heightForWidth:wide], LWPillHeight);
    XCTAssertEqual([choice heightForWidth:wide - 1], 2 * LWPillHeight + 6);
    choice.frame = NSMakeRect(0, 0, wide - 1, 74);
    XCTAssertEqual(NSMinX(choice.subviews[2].frame), 0);
    XCTAssertEqual(NSMinY(choice.subviews[2].frame), 40);
}

// MARK: - Switch

- (void)testASwitchTurnsByPointerKeyboardAndVoiceOver {
    let control = [[LWSwitchControl alloc] initWithName:@"Open at login"];
    [self.ground addSubview:control];
    let turns = [NSMutableArray<NSNumber *> new];
    control.turn = ^(BOOL isOn) { [turns addObject:@(isOn)]; };
    control.on = YES;
    XCTAssertEqualObjects(control.accessibilityValue, @YES);
    XCTAssertEqualObjects(control.accessibilitySubrole, NSAccessibilitySwitchSubrole);
    XCTAssertEqualObjects(control.accessibilityLabel, @"Open at login");
    XCTAssertEqualObjects(turns, @[]);

    [control mouseDown:[self event:NSEventTypeLeftMouseDown atX:10 in:control]];
    [control mouseUp:[self event:NSEventTypeLeftMouseUp atX:10 in:control]];
    [self.window makeFirstResponder:control];
    [self press:' ' code:kVK_Space flags:0];
    XCTAssertTrue([control accessibilityPerformPress]);
    XCTAssertEqualObjects(turns, (@[@NO, @YES, @NO]));
}

- (void)testTheHandleGlidesOnlyWhereMotionIsWanted {
    for (NSNumber *standsStill in @[@NO, @YES]) {
        let control = [[LWTestSwitch alloc] initWithName:@""];
        control.standsStill = standsStill.boolValue;
        [self.ground addSubview:control];
        [CATransaction flush];
        let handle = control.layer.sublayers.lastObject;
        let before = handle.position.x;
        control.on = YES;
        XCTAssertEqual(handle.position.x - before, 20);
        XCTAssertEqual([handle animationForKey:@"position"] == nil, standsStill.boolValue);
        [control removeFromSuperview];
    }
}

// MARK: - Level

- (LWLevelControl *)level {
    let level = [[LWLevelControl alloc] initWithName:@"HEH"];
    level.frame = NSMakeRect(20, 20, 400, LWLevelHeight);
    [self.ground addSubview:level];
    return level;
}

- (void)testTheWholeBarIsTheHandle {
    let level = [self level];
    let changes = [NSMutableArray<NSNumber *> new];
    level.change = ^(double value) { [changes addObject:@(value)]; };
    level.level = 0.9;
    [level mouseDown:[self event:NSEventTypeLeftMouseDown atX:100 in:level]];
    [level mouseDragged:[self event:NSEventTypeLeftMouseDragged atX:200 in:level]];
    [level mouseDragged:[self event:NSEventTypeLeftMouseDragged atX:900 in:level]];
    [level mouseDragged:[self event:NSEventTypeLeftMouseDragged atX:950 in:level]];
    [level mouseDragged:[self event:NSEventTypeLeftMouseDragged atX:-9 in:level]];
    [level mouseUp:[self event:NSEventTypeLeftMouseUp atX:-9 in:level]];
    [level mouseDragged:[self event:NSEventTypeLeftMouseDragged atX:200 in:level]];
    XCTAssertEqualObjects(changes, (@[@0.25, @0.5, @1, @0]));
}

- (void)testTheFillingGlidesWhilstTheLevelIsAlreadyThere {
    let level = [self level];
    level.level = 0.2;
    double (^shown)(void) = ^{ return [[level valueForKey:@"shownLevel"] doubleValue]; };
    XCTAssertEqual(shown(), 0.2);
    [level setLevel:0.8 animated:YES];
    XCTAssertEqual(level.level, 0.8);
    XCTAssertEqualObjects(level.accessibilityValue, @80);
    if (level.prefersNoMotion) return;
    XCTAssertLessThan(shown(), 0.8);
    var between = NO;
    let end = [NSDate dateWithTimeIntervalSinceNow:3];
    while (shown() < 0.8 && end.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
        between = between || (shown() > 0.25 && shown() < 0.75);
    }
    XCTAssertTrue(between);
    XCTAssertEqualWithAccuracy(shown(), 0.8, 0.0001);

    [level setLevel:0.1 animated:YES];
    level.level = 0.5;
    [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];
    XCTAssertEqual(shown(), 0.5, @"A hand on the bar ends the glide");
}

- (void)testKeyboardAndVoiceOverMoveTheLevelInEvenSteps {
    let level = [self level];
    level.level = 0.52;
    [self.window makeFirstResponder:level];
    [self pressArrow:NSRightArrowFunctionKey];
    XCTAssertEqualWithAccuracy(level.level, 0.55, 1e-9);
    [self pressArrow:NSDownArrowFunctionKey];
    XCTAssertEqualWithAccuracy(level.level, 0.5, 1e-9);
    // Together with ⌘ the arrows belong to the shelf.
    [level keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagCommand timestamp:0
                                windowNumber:self.window.windowNumber context:nil characters:@"\uF703" charactersIgnoringModifiers:@"\uF703" isARepeat:NO keyCode:kVK_RightArrow]];
    XCTAssertEqualWithAccuracy(level.level, 0.5, 1e-9);

    XCTAssertTrue([level accessibilityPerformIncrement]);
    XCTAssertEqualObjects(level.accessibilityValue, @55);
    XCTAssertEqualObjects(level.accessibilityRole, NSAccessibilitySliderRole);
    level.accessibilityValue = @20;
    XCTAssertEqualWithAccuracy(level.level, 0.2, 1e-9);
    level.enabled = NO;
    XCTAssertFalse([level accessibilityPerformDecrement]);
    [level mouseDown:[self event:NSEventTypeLeftMouseDown atX:100 in:level]];
    XCTAssertEqualWithAccuracy(level.level, 0.2, 1e-9);
}

- (void)testALevelStaysInside {
    let level = [self level];
    level.level = 7;
    XCTAssertEqual(level.level, 1);
    level.level = -1;
    XCTAssertEqual(level.level, 0);
    level.level = NAN;
    XCTAssertEqual(level.level, 0);
}

- (void)testTheLetteringOfALevelStandsInTheMiddle {
    let map = [self pictureOf:[self level] dark:NO];
    let ink = [self inkIn:map];
    XCTAssertEqualWithAccuracy(CGRectGetMinX(ink), 18 * kScale, 1);
    XCTAssertEqualWithAccuracy(map.pixelsWide - CGRectGetMaxX(ink), 18 * kScale, 1);
    XCTAssertEqualWithAccuracy(CGRectGetMidY(ink), map.pixelsHigh / 2.0, 1);
}

// MARK: - Focus

- (void)testTheTabulatorKeyShowsWhereItIs {
    let choice = [self choice];
    let control = [[LWSwitchControl alloc] initWithName:@"Open at login"];
    control.frameOrigin = NSMakePoint(0, 60);
    let level = [self level];
    level.frameOrigin = NSMakePoint(0, 120);
    [self.ground addSubview:control];
    NSArray<NSView *> *all = [choice.subviews arrayByAddingObjectsFromArray:@[control, level]];
    for (NSView *view in all) {
        [self.window makeFirstResponder:view];
        XCTAssertEqual(view.layer.borderWidth, 0);
    }
    [self.window makeFirstResponder:nil];
    [self press:'\t' code:kVK_Tab flags:0];
    for (NSView *view in all) {
        [self.window makeFirstResponder:view];
        XCTAssertEqual(view.layer.borderWidth, 3);
        XCTAssertEqual(view.layer.cornerRadius, view == level ? 16 : NSHeight(view.frame) / 2);
        XCTAssertTrue(view.canBecomeKeyView);
    }
}

- (void)testUnderlinedWordsStandLikeText {
    let choice = [self choice];
    choice.underlined = YES;
    choice.chosenIndex = 1;
    choice.frameSize = choice.intrinsicContentSize;
    let first = choice.subviews[0], chosen = choice.subviews[1];
    XCTAssertGreaterThanOrEqual(NSHeight(chosen.frame), 28);
    XCTAssertEqual(NSMinX(chosen.frame) - NSMaxX(first.frame), 20 - 2 * LWChoiceReach);
    let words = [self pictureOf:choice dark:NO];
    CGFloat (^strength)(NSView *, CGFloat) = ^(NSView *word, CGFloat y) {
        return [words colorAtX:(NSInteger)(NSMidX(word.frame) * kScale) y:(NSInteger)(y * kScale)].alphaComponent;
    };
    XCTAssertGreaterThan(strength(chosen, NSMaxY(chosen.frame) - 1), 0.9, @"The line");
    XCTAssertEqual(strength(first, NSMaxY(first.frame) - 1), 0);
    XCTAssertEqual(strength(chosen, 1), 0, @"No ground");
}

- (void)testMarkedLettersAreDarkOnYellow {
    let pill = [[LWPillButton alloc] initWithTitle:@"Miriam Feld" height:LWPillHeightLarge];
    pill.markedRange = NSMakeRange(0, 3);
    let label = [LWMarkedLabel shelfLabelWithSize:15 weight:LWShelfStrongWeight color:NSColor.shelfTextColor];
    label.stringValue = @"Miriam Feld";
    label.markedRange = NSMakeRange(0, 3);
    [label placeAtLeft:4 top:0 width:200];
    for (NSView *view in @[pill, label]) {
        [self.ground addSubview:view];
        let picture = [self pictureOf:view dark:YES];
        NSInteger yellow = 0, dark = 0, firstLight = NSIntegerMax, lastYellow = 0;
        for (NSInteger x = 0; x < picture.pixelsWide; x++) for (NSInteger y = 0; y < picture.pixelsHigh; y++) {
            let color = [[picture colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            if (color.alphaComponent < 0.95) continue;
            if (color.redComponent > 0.9 && color.blueComponent < 0.5) { yellow++; lastYellow = x; }
            else if (color.redComponent < 0.2) dark++;
            else if (color.blueComponent > 0.85) firstLight = MIN(firstLight, x);
        }
        XCTAssertGreaterThan(yellow, 300, @"%@", view);
        XCTAssertGreaterThan(dark, 40, @"%@", view);
        XCTAssertGreaterThan(firstLight, lastYellow - 2, @"%@", view);
    }
}

/// A label of the shelf in a window that is never shown.
- (LWMarkedLabel *)labelWithText:(NSString *)text in:(NSWindow *)window {
    let label = [LWMarkedLabel shelfLabelWithSize:15 weight:LWShelfStrongWeight color:NSColor.shelfTextColor];
    label.stringValue = text;
    [label placeAtLeft:4 top:0 width:200];
    [window.contentView addSubview:label];
    return label;
}

- (void)testATextIsPaintedOnceAndAgainWhenItLooksDifferent {
    let window = [[LWScaledWindow alloc] initWithContentRect:NSMakeRect(-9000, 0, 300, 100) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    window.scale = 2;
    window.contentView.wantsLayer = YES;
    window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    let first = [self labelWithText:@"Miriam Feld" in:window], second = [self labelWithText:@"Miriam Feld" in:window];
    // Nothing displays the layers of a window that is not shown.
    dispatch_block_t show = ^{ for (LWMarkedLabel *label in @[first, second]) [label.layer displayIfNeeded]; };
    show();
    id picture = first.layer.contents;
    XCTAssertNotNil(picture);
    XCTAssertEqual(second.layer.contents, picture, @"The same text is painted once");
    let width = CGImageGetWidth((__bridge CGImageRef)picture);
    XCTAssertLessThan(width, (size_t)(2 * NSWidth(first.bounds)), @"Only as wide as its letters");

    NSArray<dispatch_block_t> *changes = @[
        ^{ first.stringValue = @"Theo Lang"; }, ^{ first.markedRange = NSMakeRange(0, 4); },
        ^{ [first placeAtLeft:4 top:0 width:40]; },
        ^{ window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua]; },
        ^{ window.scale = 1; [first viewDidChangeBackingProperties]; }
    ];
    NSUInteger number = 0;
    for (dispatch_block_t change in changes) {
        change();
        show();
        XCTAssertNotNil(first.layer.contents);
        XCTAssertNotEqual(first.layer.contents, picture, @"Change %lu", number++);
        picture = first.layer.contents;
    }
    XCTAssertEqual(CGImageGetWidth((__bridge CGImageRef)picture), (size_t)NSWidth(first.bounds));
    [window close];
}

/// What the layers of a label show together.
- (NSBitmapImageRep *)layersOf:(LWMarkedLabel *)label dark:(BOOL)isDark {
    let window = [[LWScaledWindow alloc] initWithContentRect:NSMakeRect(-9000, 0, 300, 100) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    window.scale = kScale;
    window.appearance = [NSAppearance appearanceNamed:isDark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
    window.contentView.wantsLayer = YES;
    [window.contentView addSubview:label];
    [label layoutSubtreeIfNeeded];
    [label.layer displayIfNeeded];
    [CATransaction flush];
    XCTAssertEqual(label.layer.sublayers.count, 0U, @"Nothing paints the text a second time");

    let map = [self pictureOf:[[NSView alloc] initWithFrame:label.bounds] dark:isDark];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:map];
    let image = (__bridge CGImageRef)label.layer.contents;
    let width = CGImageGetWidth(image) / (CGFloat)kScale, height = CGImageGetHeight(image) / (CGFloat)kScale;
    CGContextDrawImage(NSGraphicsContext.currentContext.CGContext, CGRectMake(0, NSHeight(label.bounds) - height, width, height), image);
    NSGraphicsContext.currentContext = nil;
    [window close];
    return map;
}

- (void)testAPaintedTextLooksLikeAnyOther {
    NSArray<NSString *> *texts = @[@"Miriam Feld", @"Ein ungewöhnlich langer Name für einen Podcast über alles", @"فنجان مع عبدالرحمن", @"日本語 Podcast"];
    for (NSString *text in texts) for (NSColor *color in @[NSColor.shelfTextColor, NSColor.shelfSecondaryTextColor]) for (NSNumber *isDark in @[@NO, @YES]) {
        let painted = [LWMarkedLabel shelfLabelWithSize:14 weight:NSFontWeightRegular color:color];
        let plain = [NSTextField shelfLabelWithSize:14 weight:NSFontWeightRegular color:color];
        painted.stringValue = plain.stringValue = text;
        [painted placeAtLeft:4 top:0 width:200];
        [plain placeAtLeft:4 top:0 width:200];
        XCTAssertTrue(NSEqualRects(painted.frame, plain.frame));
        let one = [self layersOf:painted dark:isDark.boolValue], other = [self pictureOf:plain dark:isDark.boolValue];
        CGFloat strength = 0;
        for (NSInteger x = 0; x < one.pixelsWide; x++) for (NSInteger y = 0; y < one.pixelsHigh; y++) {
            strength = MAX(strength, [one colorAtX:x y:y].alphaComponent);
        }
        XCTAssertEqualWithAccuracy(strength, [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace].alphaComponent, 0.02, @"%@ dark %@", text, isDark);
        let ink = [self inkIn:one], expected = [self inkIn:other];
        XCTAssertTrue(CGRectContainsRect(CGRectInset(expected, -1, -1), ink) && CGRectContainsRect(CGRectInset(ink, -1, -1), expected), @"%@: %@ instead of %@", text,
                      NSStringFromRect(ink), NSStringFromRect(expected));
    }
}

// MARK: - For the eye

/// Every control in every state, in the temporary folder of the test host below `Controls`.
- (void)testPictures {
    let folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"Controls"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSNumber *isDark in @[@NO, @YES]) {
        let ground = [[LWControlGround alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
        ground.wantsLayer = YES;
        self.window.contentView = ground;
        self.window.appearance = [NSAppearance appearanceNamed:isDark.boolValue ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
        [ground.effectiveAppearance performAsCurrentDrawingAppearance:^{ ground.layer.backgroundColor = NSColor.shelfSheetColor.CGColor; }];
        __block var y = 20.0;
        void (^add)(NSArray<NSView *> *, CGFloat) = ^(NSArray<NSView *> *views, CGFloat height) {
            var x = 20.0;
            for (NSView *view in views) {
                view.frameOrigin = NSMakePoint(x, y);
                [ground addSubview:view];
                x += NSWidth(view.frame) + 14;
            }
            y += height + 14;
        };
        let choice = [[LWChoiceControl alloc] initWithName:@"" options:@[@"Wie der Mac", @"Hell", @"Dunkel"]];
        choice.chosenIndex = 0;
        let pale = [[LWChoiceControl alloc] initWithName:@"" options:@[@"Immer", @"Auf Wunsch"]];
        pale.chosenIndex = 1;
        pale.enabled = NO;
        add(@[choice, pale], LWPillHeight);
        let off = [[LWSwitchControl alloc] initWithName:@""], on = [[LWSwitchControl alloc] initWithName:@""];
        on.on = YES;
        add(@[off, on], 30);
        for (NSNumber *height in @[@(LWPillHeight), @(LWPillHeightLarge)]) {
            let plain = [[LWPillButton alloc] initWithTitle:@"Abmelden" height:height.doubleValue];
            let main = [[LWPillButton alloc] initWithTitle:@"Anmelden" height:height.doubleValue];
            main.fillColor = NSColor.shelfTextColor;
            main.letteringColor = NSColor.shelfPaperColor;
            let color = [[LWPillButton alloc] initWithTitle:@"Live hören" height:height.doubleValue];
            color.fillColor = [NSColor colorWithShelfValue:0xffd84d];
            color.letteringColor = [NSColor colorWithShelfValue:0x15181c];
            color.icon = [NSImage imageWithSystemSymbolName:@"play.fill" accessibilityDescription:nil];
            color.frameSize = color.intrinsicContentSize;
            let sign = [[LWPillButton alloc] initWithTitle:@"" height:height.doubleValue];
            sign.icon = [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:nil];
            let lit = [[LWPillButton alloc] initWithTitle:@"Zeiger" height:height.doubleValue];
            [lit pointerIsOver:YES down:NO];
            add(@[plain, main, color, sign, lit], height.doubleValue);
        }
        for (NSNumber *value in @[@0.07, @0.6]) {
            let level = [[LWLevelControl alloc] initWithName:@"Lautstärke"];
            level.frameSize = NSMakeSize(452, LWLevelHeight);
            level.level = value.doubleValue;
            if (value.doubleValue > 0.5) {
                level.fillColor = [NSColor colorWithShelfValue:0x0a6b6e];
                level.letteringColor = NSColor.whiteColor;
            }
            add(@[level], LWLevelHeight);
        }
        // Drawn from the layers, because switches consist of nothing else.
        self.window.frameOrigin = NSMakePoint(-9000, 0);
        [ground layoutSubtreeIfNeeded];
        [ground displayIfNeeded];
        [CATransaction flush];
        let map = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:600 * kScale pixelsHigh:400 * kScale bitsPerSample:8 samplesPerPixel:4
                                                            hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        let context = [NSGraphicsContext graphicsContextWithBitmapImageRep:map];
        CGContextTranslateCTM(context.CGContext, 0, 400 * kScale);
        CGContextScaleCTM(context.CGContext, kScale, -kScale);
        [ground.layer renderInContext:context.CGContext];
        let path = [folder stringByAppendingFormat:@"/%@.png", isDark.boolValue ? @"dark" : @"light"];
        XCTAssertTrue([[map representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES]);
    }
}

@end
