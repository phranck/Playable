//
//  LWShelfCommands.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfCommands.h"
#import "LWSettingsView.h"
#import "LWPlayerHost.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"
#import "LWShelfWords.h"
#import "LWShortcutOverlay.h"
#import "LWShortcutPlaces.h"
#import "Macros.h"

@interface LWShelfCommands ()
@property (nonatomic, weak) LWShelfWindow *window;
@property (nonatomic, strong) id<LWShelfSource> source;
@property (nonatomic, readonly) LWShelfView *shelf;
@property (nonatomic, readonly, nullable) LWSettingsView *sections;
/// The items whose names and keys depend on what is open and pinned.
@property (nonatomic, copy) NSArray<NSMenuItem *> *items;
@end

@implementation LWShelfCommands

- (instancetype)initWithWindow:(LWShelfWindow *)window source:(id<LWShelfSource>)source {
    if (!(self = [super init])) return nil;

    _window = window;
    _source = source;
    _items = @[];
    window.keyFilter = ^(NSEvent *event, BOOL isLeft) { return [self useKey:event isLeft:isLeft]; };
    @weakify(self);
    _overlay = [[LWShortcutOverlay alloc] initWithLayer:self.shelf.badges spots:^{ @strongify(self); return self ? [self badgeSpots] : @[]; }];
    window.modifiersDidChange = ^(NSEvent *event) {
        @strongify(self);
        [self.overlay modifiersDidChange:event];
    };
    window.mouseWasPressed = ^{ @strongify(self); [self.overlay keyWasPressed]; };
    return self;
}

- (LWShelfView *)shelf { return (LWShelfView *)self.window.contentView; }

- (LWSettingsView *)sections {
    let content = self.shelf.openContent;
    return [content isKindOfClass:LWSettingsView.class] ? (LWSettingsView *)content : nil;
}

- (LWShortcutPlace)place { return self.shelf.state.openPage == LWShelfPageSettings ? LWShortcutPlaceSections : LWShortcutPlaceShelf; }

// MARK: - Keys

- (BOOL)useKey:(NSEvent *)event isLeft:(BOOL)isLeft {
    [self.overlay keyWasPressed];
    let shortcut = [LWShortcutMap.shelfMap shortcutForEvent:event place:self.place];
    if (!shortcut || !(isLeft || [self isFree:shortcut]) || ![self canCarryOut:shortcut]) return NO;

    // Held down, only walking along the shelf and through an episode goes on.
    let walks = shortcut.command == LWShortcutCommandFocusPrevious || shortcut.command == LWShortcutCommandFocusNext
        || shortcut.command == LWShortcutCommandMoveBookLeft || shortcut.command == LWShortcutCommandMoveBookRight
        || shortcut.command == LWShortcutCommandSkipBack || shortcut.command == LWShortcutCommandSkipAhead;
    if (!event.isARepeat || walks) [self carryOut:shortcut];
    return YES;
}

/// Whether a key may be used before whatever holds the focus has seen it.
- (BOOL)isFree:(LWShortcut *)shortcut {
    switch (shortcut.yield) {
        case LWShortcutYieldToNobody: return YES;
        case LWShortcutYieldToText: return !self.shelf.isWriting && !(shortcut.command == LWShortcutCommandToggleSound && self.shelf.pressesFocus);
        case LWShortcutYieldToFocus: return NO;
    }
}

// MARK: - Badges

- (NSArray<LWShortcutSpot *> *)badgeSpots {
    // The window may have come to another display since the last time.
    self.shelf.badges.contentsScale = self.window.backingScaleFactor;
    let place = self.place;
    let useful = [NSMutableArray<LWShortcut *> new];
    for (LWShortcut *shortcut in LWShortcutMap.shelfMap.shortcuts) {
        let applies = shortcut.place == LWShortcutPlaceEverywhere || shortcut.place == place;
        if (applies && [self canCarryOut:shortcut] && [self changesSomething:shortcut]) [useful addObject:shortcut];
    }
    let places = [[LWShortcutPlaces alloc] initWithShelf:self.shelf player:self.player digits:^(NSInteger digit) { return [self podcastAtDigit:digit]; }];
    return [places spotsForShortcuts:useful];
}

/// Whether a shortcut does more than to confirm what is open already.
- (BOOL)changesSomething:(LWShortcut *)shortcut {
    let state = self.shelf.state;
    switch (shortcut.command) {
        case LWShortcutCommandOpenPage: return state.openPage != shortcut.number;
        case LWShortcutCommandOpenPodcast: return ![state.openBook.identifier isEqualToString:[self podcastAtDigit:shortcut.number]];
        case LWShortcutCommandOpenSection: return self.sections.openIndex != (NSUInteger)shortcut.number - 1;
        case LWShortcutCommandToggleSound: return [self isFree:shortcut];
        default: return YES;
    }
}

// MARK: - What they do

/// The spine a step away from another one, or `nil`. Without a start the way begins outside of the shelf at the left.
- (NSView *)spineBeside:(NSUInteger)start step:(NSInteger)step {
    let spines = self.shelf.spines;
    let index = (start == NSNotFound ? -1 : (NSInteger)start) + step;
    return index >= 0 && index < (NSInteger)spines.count ? spines[(NSUInteger)index] : nil;
}

- (NSUInteger)focusStart {
    let focused = self.shelf.focusedSpineIndex;
    return focused == NSNotFound ? self.shelf.openSpineIndex : focused;
}

- (NSString *)podcastAtDigit:(NSInteger)digit { return [self.source podcastAtDigit:(NSUInteger)digit]; }

- (BOOL)canCarryOut:(LWShortcut *)shortcut {
    let shelf = self.shelf;
    let sections = self.sections;
    switch (shortcut.command) {
        case LWShortcutCommandOpenPage: return [shelf offersPage:shortcut.number];
        case LWShortcutCommandOpenPodcast: return [self podcastAtDigit:shortcut.number] != nil;
        case LWShortcutCommandOpenSection: return shortcut.number <= (NSInteger)sections.spines.count;
        case LWShortcutCommandPreviousSpine: return [self spineBeside:shelf.openSpineIndex step:-1] != nil;
        case LWShortcutCommandNextSpine: return [self spineBeside:shelf.openSpineIndex step:1] != nil;
        case LWShortcutCommandFocusPrevious:
        case LWShortcutCommandFocusNext: return shelf.spines.count > 0;
        case LWShortcutCommandMoveBookLeft: return [shelf canMoveBook:shelf.focusedBook by:-1];
        case LWShortcutCommandMoveBookRight: return [shelf canMoveBook:shelf.focusedBook by:1];
        case LWShortcutCommandPreviousSection:
        case LWShortcutCommandNextSection: return sections != nil;
        case LWShortcutCommandTogglePlayer:
        case LWShortcutCommandToggleSpeakers: return self.player.isShown;
        case LWShortcutCommandToggleSound: return self.player.canToggleSound;
        case LWShortcutCommandSkipBack:
        case LWShortcutCommandSkipAhead: return self.player.canSkip;
        case LWShortcutCommandGoBack: return shelf.topmostLevel != nil;
    }
}

- (void)carryOut:(LWShortcut *)shortcut {
    LWShelfNoteAction(self.shelf);
    let shelf = self.shelf;
    let sections = self.sections;
    switch (shortcut.command) {
        case LWShortcutCommandOpenPage:
            // The search takes the focus back into its field, also where it is open.
            if (shortcut.number == LWShelfPageSearch) shelf.search(@"");
            else if (shelf.state.openPage != shortcut.number) [shelf togglePage:shortcut.number];
            break;
        case LWShortcutCommandOpenPodcast: {
            let podcast = [self podcastAtDigit:shortcut.number];
            if (![shelf.state.openBook.identifier isEqualToString:podcast]) [shelf toggleBook:podcast];
            break;
        }
        case LWShortcutCommandOpenSection: [sections openSectionAtIndex:(NSUInteger)shortcut.number - 1]; break;
        case LWShortcutCommandPreviousSpine: [[self spineBeside:shelf.openSpineIndex step:-1] accessibilityPerformPress]; break;
        case LWShortcutCommandNextSpine: [[self spineBeside:shelf.openSpineIndex step:1] accessibilityPerformPress]; break;
        case LWShortcutCommandFocusPrevious: [self.window makeFirstResponder:[self spineBeside:self.focusStart step:-1] ?: shelf.spines.firstObject]; break;
        case LWShortcutCommandFocusNext: [self.window makeFirstResponder:[self spineBeside:self.focusStart step:1] ?: shelf.spines.lastObject]; break;
        case LWShortcutCommandMoveBookLeft: [shelf moveBook:shelf.focusedBook by:-1]; break;
        case LWShortcutCommandMoveBookRight: [shelf moveBook:shelf.focusedBook by:1]; break;
        case LWShortcutCommandPreviousSection: if (sections.openIndex > 0) [sections openSectionAtIndex:sections.openIndex - 1]; break;
        case LWShortcutCommandNextSection: if (sections.openIndex + 1 < sections.spines.count) [sections openSectionAtIndex:sections.openIndex + 1]; break;
        case LWShortcutCommandTogglePlayer: [self.player togglePlayerSize:nil]; break;
        case LWShortcutCommandToggleSpeakers: [self.player togglePlayerSpeakers:nil]; break;
        case LWShortcutCommandToggleSound: [self.player togglePlayerSound:nil]; break;
        case LWShortcutCommandSkipBack: [self.player skipPlayerBack:nil]; break;
        case LWShortcutCommandSkipAhead: [self.player skipPlayerAhead:nil]; break;
        case LWShortcutCommandGoBack: [shelf goBack]; break;
    }
}

- (void)openSettings { [self open:[LWShortcutMap.shelfMap shortcutForCommand:LWShortcutCommandOpenPage number:LWShelfPageSettings]]; }

/// Carries out something from the menu bar, which is there also whilst the window is not.
- (void)open:(LWShortcut *)shortcut {
    if (!self.window.isVisible) [self.window comeForward];
    if ([self canCarryOut:shortcut]) [self carryOut:shortcut];
}

// MARK: - The menu bar

- (NSMenuItem *)itemForCommand:(LWShortcutCommand)command number:(NSInteger)number title:(NSString *)title {
    LWShortcut *shortcut = [LWShortcutMap.shelfMap shortcutForCommand:command number:number];
    let item = [[NSMenuItem alloc] initWithTitle:title action:@selector(chooseItem:) keyEquivalent:shortcut.key];
    item.keyEquivalentModifierMask = shortcut.modifiers;
    item.target = self;
    item.representedObject = shortcut;
    return item;
}

- (NSMenuItem *)newItemForPage:(LWShelfPage)page title:(NSString *)title { return [self itemForCommand:LWShortcutCommandOpenPage number:page title:title]; }

- (void)chooseItem:(NSMenuItem *)item { [self open:item.representedObject]; }

- (void)addItemsToMenu:(NSMenu *)menu {
    let items = [NSMutableArray<NSMenuItem *> new];
    for (LWShortcut *shortcut in LWShortcutMap.shelfMap.shortcuts) {
        let isPage = shortcut.command == LWShortcutCommandOpenPage && shortcut.place == LWShortcutPlaceShelf;
        let isDigit = shortcut.command == LWShortcutCommandOpenPodcast || shortcut.command == LWShortcutCommandOpenSection;
        if (isPage || isDigit) [items addObject:[self itemForCommand:shortcut.command number:shortcut.number title:isPage ? [LWShelfWords nameOfPage:shortcut.number] : @""]];
    }
    self.items = items;
    let left = [self itemForCommand:LWShortcutCommandPreviousSpine number:0 title:NSLocalizedString(@"One Spine to the Left", @"Main Menu Item Title")];
    let right = [self itemForCommand:LWShortcutCommandNextSpine number:0 title:NSLocalizedString(@"One Spine to the Right", @"Main Menu Item Title")];
    let moveLeft = [self itemForCommand:LWShortcutCommandMoveBookLeft number:0 title:NSLocalizedString(@"Move Book to the Left", @"Main Menu Item Title and VoiceOver")];
    let moveRight = [self itemForCommand:LWShortcutCommandMoveBookRight number:0 title:NSLocalizedString(@"Move Book to the Right", @"Main Menu Item Title and VoiceOver")];

    // Each kind gets its own group.
    LWShortcut *last = nil;
    for (NSMenuItem *item in [items arrayByAddingObjectsFromArray:@[left, right, moveLeft, moveRight]]) {
        LWShortcut *shortcut = item.representedObject;
        let isNewGroup = last && shortcut.command != last.command && shortcut.command != LWShortcutCommandNextSpine && shortcut.command != LWShortcutCommandMoveBookRight;
        if (isNewGroup) [menu addItem:NSMenuItem.separatorItem];
        [menu addItem:item];
        last = shortcut;
    }
    menu.delegate = self;
    [self refreshMenu];
}

- (void)menuNeedsUpdate:(NSMenu *)menu { [self refreshMenu]; }

- (void)refreshMenu {
    let place = self.place;
    let sections = self.sections.spines;
    for (NSMenuItem *item in self.items) {
        LWShortcut *shortcut = item.representedObject;
        // Digits mean something else inside of the settings, and a key may stand in the menu only once.
        item.keyEquivalent = shortcut.place == place ? shortcut.key : @"";
        if (shortcut.command == LWShortcutCommandOpenPage) continue;

        NSString *name = nil;
        if (shortcut.command == LWShortcutCommandOpenPodcast) {
            let identifier = [self podcastAtDigit:shortcut.number];
            for (LWShelfPodcast *podcast in identifier ? self.source.podcasts : @[]) if ([podcast.identifier isEqualToString:identifier]) name = podcast.name;
        }
        else if (shortcut.number <= (NSInteger)sections.count) name = sections[(NSUInteger)shortcut.number - 1].accessibilityLabel;
        item.title = name ?: @"";
        item.hidden = !name;
    }
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    LWShortcut *shortcut = item.representedObject;
    let opens = shortcut.command == LWShortcutCommandOpenPage || shortcut.command == LWShortcutCommandOpenPodcast;
    if (!opens && !self.window.isVisible) return NO;

    // A key the window did not want belongs to whatever holds the focus.
    let event = NSApp.currentEvent;
    let isKey = event.type == NSEventTypeKeyDown && [LWShortcutMap.shelfMap shortcutForEvent:event place:self.place] == shortcut;
    return !(isKey && self.window.isKeyWindow && ![self isFree:shortcut]) && [self canCarryOut:shortcut];
}

@end
