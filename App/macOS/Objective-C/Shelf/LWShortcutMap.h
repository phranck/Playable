//
//  LWShortcutMap.h
//  Every shortcut of the shelf window.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// What a shortcut does.
typedef NS_ENUM(NSInteger, LWShortcutCommand) {
    /// Opens a page and never closes it. The number is its `LWShelfPage`.
    LWShortcutCommandOpenPage,
    /// Opens the pinned podcast whose digit is the number.
    LWShortcutCommandOpenPodcast,
    /// Opens a section of the open page. The number counts from 1.
    LWShortcutCommandOpenSection,
    /// Opens the spine beside the open one.
    LWShortcutCommandPreviousSpine,
    LWShortcutCommandNextSpine,
    /// Moves the focus to the spine beside.
    LWShortcutCommandFocusPrevious,
    LWShortcutCommandFocusNext,
    /// Moves the focused book one place further.
    LWShortcutCommandMoveBookLeft,
    LWShortcutCommandMoveBookRight,
    /// Opens the section beside the open one.
    LWShortcutCommandPreviousSection,
    LWShortcutCommandNextSection,
    /// Makes the player large or small.
    LWShortcutCommandTogglePlayer,
    /// Opens the speakers beside the large player or closes them. From the small one it opens both.
    LWShortcutCommandToggleSpeakers,
    /// Pauses or plays.
    LWShortcutCommandToggleSound,
    /// Go one step back or ahead in an episode.
    LWShortcutCommandSkipBack,
    LWShortcutCommandSkipAhead,
    /// Closes exactly one level.
    LWShortcutCommandGoBack
};

/// Where a shortcut applies.
typedef NS_ENUM(NSInteger, LWShortcutPlace) {
    LWShortcutPlaceEverywhere,
    /// Only whilst no page with sections is open.
    LWShortcutPlaceShelf,
    /// Only whilst a page with sections is open, such as the settings.
    LWShortcutPlaceSections
};

/// Who may use the key before the shelf does.
typedef NS_ENUM(NSInteger, LWShortcutYield) {
    LWShortcutYieldToNobody,
    /// A text that is being edited.
    LWShortcutYieldToText,
    /// Whatever holds the focus, such as a slider for the arrows.
    LWShortcutYieldToFocus
};

/// One key and what it does.
@interface LWShortcut : NSObject

/**
 A shortcut.

 @param command   What it does.
 @param number    Which page, podcast or section it means, otherwise 0.
 @param key       The character as in `keyEquivalent` of a menu item.
 @param modifiers The keys held with it.
 @param place     Where it applies.
 @return The shortcut.
 */
- (instancetype)initWithCommand:(LWShortcutCommand)command number:(NSInteger)number key:(NSString *)key
                      modifiers:(NSEventModifierFlags)modifiers place:(LWShortcutPlace)place NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) LWShortcutCommand command;
@property (nonatomic, readonly) NSInteger number;
@property (nonatomic, copy, readonly) NSString *key;
@property (nonatomic, readonly) NSEventModifierFlags modifiers;
@property (nonatomic, readonly) LWShortcutPlace place;

/// Who may use the key first. It follows from the key: what writes or moves in a text belongs to the text.
@property (nonatomic, readonly) LWShortcutYield yield;

/// The key as a menu shows it, such as "⌘4".
@property (nonatomic, copy, readonly) NSString *text;

@end

/**
 The only list of shortcuts. The menu bar, the badges and the keyboard all read it.

 A shortcut stands here only once its function exists. Keys every Mac app has, such as ⌘W, stay in the main menu.
 */
@interface LWShortcutMap : NSObject

/// The shortcuts of the shelf window.
@property (class, nonatomic, readonly) LWShortcutMap *shelfMap;

/**
 A list of one's own, for tests.

 @param shortcuts The shortcuts.
 @return The map.
 */
- (instancetype)initWithShortcuts:(NSArray<LWShortcut *> *)shortcuts NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, copy, readonly) NSArray<LWShortcut *> *shortcuts;

/// Pairs of shortcuts that would answer the same key at the same place. Empty in a sound map.
@property (nonatomic, copy, readonly) NSArray<NSArray<LWShortcut *> *> *conflicts;

/**
 The shortcut a key press means.

 @param event The key press.
 @param place `LWShortcutPlaceShelf` or `LWShortcutPlaceSections`.
 @return The shortcut, or `nil`.
 */
- (nullable LWShortcut *)shortcutForEvent:(NSEvent *)event place:(LWShortcutPlace)place;

/**
 The first shortcut for a command.

 @param command What it does.
 @param number  Which one, or 0.
 @return The shortcut, or `nil` where the command has no key.
 */
- (nullable LWShortcut *)shortcutForCommand:(LWShortcutCommand)command number:(NSInteger)number;

@end

NS_ASSUME_NONNULL_END
