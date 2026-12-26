//
//  LWShortcutMapTests.m
//  The one table of shortcuts: no key twice, and every key within reach on German and American keyboards.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Carbon/Carbon.h>
#import <XCTest/XCTest.h>
#import "LWShelfDigits.h"
#import "LWShelfState.h"
#import "LWShortcutMap.h"
#import "Macros.h"

@interface LWShortcutMapTests : XCTestCase
@end

/// What a keyboard layout writes for a key, or `nil` where this Mac does not have the layout.
static NSString *Written(NSString *layout, unsigned short key, NSEventModifierFlags flags) {
    NSArray *sources = CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)@{(__bridge id)kTISPropertyInputSourceID: layout}, true));
    if (!sources.count) return nil;
    let data = (__bridge NSData *)TISGetInputSourceProperty((__bridge TISInputSourceRef)sources.firstObject, kTISPropertyUnicodeKeyLayoutData);
    UInt32 dead = 0, state = flags & NSEventModifierFlagShift ? shiftKey >> 8 : 0;
    UniChar text[4];
    UniCharCount length = 0;
    UCKeyTranslate(data.bytes, key, kUCKeyActionDown, state, LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &dead, 4, &length, text);
    return [NSString stringWithCharacters:text length:length];
}

static NSEvent *Press(NSString *text, unsigned short key, NSEventModifierFlags flags) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:0 context:nil
                          characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:key];
}

@implementation LWShortcutMapTests

- (LWShortcutMap *)map { return LWShortcutMap.shelfMap; }

- (void)testNoKeyMeansTwoThings { XCTAssertEqualObjects(self.map.conflicts, @[]); }

- (void)testAConflictIsFound {
    let everywhere = [[LWShortcut alloc] initWithCommand:LWShortcutCommandTogglePlayer number:0 key:@"p" modifiers:NSEventModifierFlagCommand place:LWShortcutPlaceEverywhere];
    let shelf = [[LWShortcut alloc] initWithCommand:LWShortcutCommandGoBack number:0 key:@"p" modifiers:NSEventModifierFlagCommand place:LWShortcutPlaceShelf];
    let sections = [[LWShortcut alloc] initWithCommand:LWShortcutCommandNextSpine number:0 key:@"p" modifiers:NSEventModifierFlagCommand place:LWShortcutPlaceSections];
    let clashing = [[LWShortcutMap alloc] initWithShortcuts:@[everywhere, shelf]];
    let sound = [[LWShortcutMap alloc] initWithShortcuts:@[shelf, sections]];
    XCTAssertEqual(clashing.conflicts.count, 1);
    XCTAssertEqual(sound.conflicts.count, 0);
}

- (void)testDigitsBelongToThePodcastsOrToTheSections {
    let four = Press(@"4", kVK_ANSI_4, NSEventModifierFlagCommand);
    let podcast = [self.map shortcutForEvent:four place:LWShortcutPlaceShelf];
    XCTAssertEqual(podcast.command, LWShortcutCommandOpenPodcast);
    XCTAssertEqual(podcast.number, 4);
    let section = [self.map shortcutForEvent:four place:LWShortcutPlaceSections];
    XCTAssertEqual(section.command, LWShortcutCommandOpenSection);
    XCTAssertEqual(section.number, 4);
}

- (void)testEveryKeyIsReachedOnGermanAndAmericanKeyboards {
    NSDictionary<NSString *, NSNumber *> *keys = @{@"1": @(kVK_ANSI_1), @"2": @(kVK_ANSI_2), @"3": @(kVK_ANSI_3), @"4": @(kVK_ANSI_4), @"5": @(kVK_ANSI_5),
        @"6": @(kVK_ANSI_6), @"7": @(kVK_ANSI_7), @"8": @(kVK_ANSI_8), @"9": @(kVK_ANSI_9), @",": @(kVK_ANSI_Comma), @"p": @(kVK_ANSI_P), @"f": @(kVK_ANSI_F), @" ": @(kVK_Space)};
    NSUInteger layouts = 0;
    for (NSString *layout in @[@"com.apple.keylayout.German", @"com.apple.keylayout.US"]) {
        if (!Written(layout, kVK_ANSI_P, 0)) continue;
        layouts++;
        for (LWShortcut *shortcut in self.map.shortcuts) {
            let key = keys[shortcut.key];
            // Arrows and Escape lie on no layout.
            if (!key) continue;
            let text = Written(layout, key.unsignedShortValue, shortcut.modifiers);
            let place = shortcut.place == LWShortcutPlaceSections ? LWShortcutPlaceSections : LWShortcutPlaceShelf;
            XCTAssertEqualObjects([self.map shortcutForEvent:Press(text, key.unsignedShortValue, shortcut.modifiers) place:place], shortcut, @"%@ on %@", shortcut.text, layout);
        }
    }
    XCTAssertEqual(layouts, 2);
}

- (void)testDigitsAreReachedWhereTheyNeedShift {
    let four = [self.map shortcutForEvent:Press(@"'", kVK_ANSI_4, NSEventModifierFlagCommand) place:LWShortcutPlaceShelf];
    XCTAssertEqual(four.number, 4, @"A French keyboard writes an apostrophe there");
}

- (void)testOtherModifiersMeanSomethingElse {
    for (NSNumber *more in @[@(NSEventModifierFlagShift), @(NSEventModifierFlagOption), @(NSEventModifierFlagControl)]) {
        XCTAssertNil([self.map shortcutForEvent:Press(@"p", kVK_ANSI_P, NSEventModifierFlagCommand | more.unsignedIntegerValue) place:LWShortcutPlaceShelf]);
    }
    XCTAssertNil([self.map shortcutForEvent:Press(@"4", kVK_ANSI_4, 0) place:LWShortcutPlaceShelf]);
    let locked = Press(@"P", kVK_ANSI_P, NSEventModifierFlagCommand | NSEventModifierFlagCapsLock);
    XCTAssertEqual([self.map shortcutForEvent:locked place:LWShortcutPlaceShelf].command, LWShortcutCommandTogglePlayer);
    // With shift held, a layout delivers the capital letter.
    let speakers = Press(@"A", kVK_ANSI_A, NSEventModifierFlagCommand | NSEventModifierFlagShift);
    XCTAssertEqual([self.map shortcutForEvent:speakers place:LWShortcutPlaceSections].command, LWShortcutCommandToggleSpeakers);
    XCTAssertNil([self.map shortcutForEvent:Press(@"a", kVK_ANSI_A, NSEventModifierFlagCommand) place:LWShortcutPlaceShelf], @"Select All");
    let arrow = [NSString stringWithFormat:@"%C", (unichar)NSRightArrowFunctionKey];
    let right = Press(arrow, kVK_RightArrow, NSEventModifierFlagCommand | NSEventModifierFlagFunction | NSEventModifierFlagNumericPad);
    XCTAssertEqual([self.map shortcutForEvent:right place:LWShortcutPlaceShelf].command, LWShortcutCommandNextSpine);
}

- (void)testShortcutsReadAsOnTheKeyboard {
    let texts = [NSMutableSet<NSString *> setWithArray:[self.map.shortcuts valueForKey:@"text"]];
    for (NSString *text in @[@"⌘1", @"⌘3", @"⌘F", @"⌘4", @"⌘9", @"⌘P", @"⇧⌘A", @"⌘,", @"⌘←", @"⌘→", @"Esc"]) XCTAssertTrue([texts containsObject:text], @"%@", text);
}

- (void)testWhatDoesNotExistYetIsMissing {
    let keys = [NSMutableSet<NSString *> setWithArray:[self.map.shortcuts valueForKey:@"key"]];
    XCTAssertFalse([keys containsObject:@"t"]);
    XCTAssertFalse([keys containsObject:@"z"]);
}

@end
