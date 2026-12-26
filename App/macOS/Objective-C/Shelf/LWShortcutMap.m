//
//  LWShortcutMap.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Carbon/Carbon.h>
#import "LWShortcutMap.h"
#import "LWShelfDigits.h"
#import "LWShelfState.h"
#import "Macros.h"

static const NSEventModifierFlags kModifiers = NSEventModifierFlagCommand | NSEventModifierFlagShift | NSEventModifierFlagOption | NSEventModifierFlagControl;
/// The digits reach the first nine sections.
static const NSInteger kSections = 9;

static NSString *const kEscape = @"\x1b";
static NSString *const kSpace = @" ";

static NSString *Arrow(unichar key) { return [NSString stringWithCharacters:&key length:1]; }

@implementation LWShortcut

- (instancetype)initWithCommand:(LWShortcutCommand)command number:(NSInteger)number key:(NSString *)key
                      modifiers:(NSEventModifierFlags)modifiers place:(LWShortcutPlace)place {
    if (!(self = [super init])) return nil;

    _command = command;
    _number = number;
    _key = [key copy];
    _modifiers = modifiers;
    _place = place;
    return self;
}

- (BOOL)isArrow { return [self.key isEqualToString:Arrow(NSLeftArrowFunctionKey)] || [self.key isEqualToString:Arrow(NSRightArrowFunctionKey)]; }

- (LWShortcutYield)yield {
    if (self.isArrow) return self.modifiers ? LWShortcutYieldToText : LWShortcutYieldToFocus;
    return self.modifiers ? LWShortcutYieldToNobody : LWShortcutYieldToText;
}

- (NSString *)text {
    let text = NSMutableString.new;
    if (self.modifiers & NSEventModifierFlagControl) [text appendString:@"⌃"];
    if (self.modifiers & NSEventModifierFlagOption) [text appendString:@"⌥"];
    if (self.modifiers & NSEventModifierFlagShift) [text appendString:@"⇧"];
    if (self.modifiers & NSEventModifierFlagCommand) [text appendString:@"⌘"];
    if ([self.key isEqualToString:kEscape]) [text appendString:@"Esc"];
    else if ([self.key isEqualToString:kSpace]) [text appendString:NSLocalizedString(@"Space", @"The space bar on a badge")];
    else if ([self.key isEqualToString:Arrow(NSLeftArrowFunctionKey)]) [text appendString:@"←"];
    else if ([self.key isEqualToString:Arrow(NSRightArrowFunctionKey)]) [text appendString:@"→"];
    else [text appendString:self.key.uppercaseString];
    return text;
}

- (NSString *)description { return [NSString stringWithFormat:@"<%@ %@ %ld/%ld>", self.className, self.text, self.command, self.number]; }

@end

/// The digit printed on a key, also where a layout writes it only with shift, or `nil`.
static NSString *DigitOnKey(unsigned short key) {
    static const unsigned short digits[] = {kVK_ANSI_0, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9};
    for (NSUInteger i = 0; i < sizeof digits / sizeof *digits; i++) if (digits[i] == key) return @(i).stringValue;
    return nil;
}

@implementation LWShortcutMap

+ (LWShortcutMap *)shelfMap {
    static LWShortcutMap *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        let shortcuts = [NSMutableArray<LWShortcut *> new];
        void (^add)(LWShortcutCommand, NSInteger, NSString *, NSEventModifierFlags, LWShortcutPlace) =
            ^(LWShortcutCommand command, NSInteger number, NSString *key, NSEventModifierFlags modifiers, LWShortcutPlace place) {
                [shortcuts addObject:[[LWShortcut alloc] initWithCommand:command number:number key:key modifiers:modifiers place:place]];
            };
        let left = Arrow(NSLeftArrowFunctionKey), right = Arrow(NSRightArrowFunctionKey);

        add(LWShortcutCommandOpenPage, LWShelfPageToday, @"1", NSEventModifierFlagCommand, LWShortcutPlaceShelf);
        add(LWShortcutCommandOpenPage, LWShelfPageAllPodcasts, @"2", NSEventModifierFlagCommand, LWShortcutPlaceShelf);
        add(LWShortcutCommandOpenPage, LWShelfPageBrowse, @"3", NSEventModifierFlagCommand, LWShortcutPlaceShelf);
        add(LWShortcutCommandOpenPage, LWShelfPageSearch, @"f", NSEventModifierFlagCommand, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandOpenPage, LWShelfPageSettings, @",", NSEventModifierFlagCommand, LWShortcutPlaceEverywhere);
        for (NSUInteger digit = LWShelfFirstDigit; digit <= LWShelfLastDigit; digit++) {
            add(LWShortcutCommandOpenPodcast, (NSInteger)digit, @(digit).stringValue, NSEventModifierFlagCommand, LWShortcutPlaceShelf);
        }
        for (NSInteger section = 1; section <= kSections; section++) {
            add(LWShortcutCommandOpenSection, section, @(section).stringValue, NSEventModifierFlagCommand, LWShortcutPlaceSections);
        }
        add(LWShortcutCommandPreviousSpine, 0, left, NSEventModifierFlagCommand, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandNextSpine, 0, right, NSEventModifierFlagCommand, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandFocusPrevious, 0, left, 0, LWShortcutPlaceShelf);
        add(LWShortcutCommandFocusNext, 0, right, 0, LWShortcutPlaceShelf);
        add(LWShortcutCommandMoveBookLeft, 0, left, NSEventModifierFlagOption | NSEventModifierFlagCommand, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandMoveBookRight, 0, right, NSEventModifierFlagOption | NSEventModifierFlagCommand, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandPreviousSection, 0, left, 0, LWShortcutPlaceSections);
        add(LWShortcutCommandNextSection, 0, right, 0, LWShortcutPlaceSections);
        add(LWShortcutCommandTogglePlayer, 0, @"p", NSEventModifierFlagCommand, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandToggleSpeakers, 0, @"a", NSEventModifierFlagShift | NSEventModifierFlagCommand, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandToggleSound, 0, kSpace, 0, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandSkipBack, 0, left, NSEventModifierFlagOption, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandSkipAhead, 0, right, NSEventModifierFlagOption, LWShortcutPlaceEverywhere);
        add(LWShortcutCommandGoBack, 0, kEscape, 0, LWShortcutPlaceEverywhere);
        map = [[self alloc] initWithShortcuts:shortcuts];
    });
    return map;
}

- (instancetype)initWithShortcuts:(NSArray<LWShortcut *> *)shortcuts {
    if (!(self = [super init])) return nil;

    _shortcuts = [shortcuts copy];
    return self;
}

- (NSArray<NSArray<LWShortcut *> *> *)conflicts {
    let conflicts = [NSMutableArray<NSArray<LWShortcut *> *> new];
    for (NSUInteger i = 0; i < self.shortcuts.count; i++) {
        for (NSUInteger k = i + 1; k < self.shortcuts.count; k++) {
            let one = self.shortcuts[i], other = self.shortcuts[k];
            let meet = one.place == other.place || one.place == LWShortcutPlaceEverywhere || other.place == LWShortcutPlaceEverywhere;
            if (meet && one.modifiers == other.modifiers && [one.key isEqualToString:other.key]) [conflicts addObject:@[one, other]];
        }
    }
    return conflicts;
}

- (LWShortcut *)shortcutForKey:(NSString *)key modifiers:(NSEventModifierFlags)modifiers place:(LWShortcutPlace)place {
    for (LWShortcut *shortcut in self.shortcuts) {
        let applies = shortcut.place == LWShortcutPlaceEverywhere || shortcut.place == place;
        if (applies && shortcut.modifiers == modifiers && [shortcut.key isEqualToString:key]) return shortcut;
    }
    return nil;
}

- (LWShortcut *)shortcutForEvent:(NSEvent *)event place:(LWShortcutPlace)place {
    let modifiers = event.modifierFlags & kModifiers;
    // Some layouts write other letters with the command key held, and that is what menus follow.
    return [self shortcutForKey:event.characters.lowercaseString ?: @"" modifiers:modifiers place:place]
        ?: [self shortcutForKey:event.charactersIgnoringModifiers.lowercaseString ?: @"" modifiers:modifiers place:place]
        ?: [self shortcutForKey:DigitOnKey(event.keyCode) ?: @"" modifiers:modifiers place:place];
}

- (LWShortcut *)shortcutForCommand:(LWShortcutCommand)command number:(NSInteger)number {
    for (LWShortcut *shortcut in self.shortcuts) if (shortcut.command == command && shortcut.number == number) return shortcut;
    return nil;
}

@end
