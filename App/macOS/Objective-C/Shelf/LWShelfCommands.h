//
//  LWShelfCommands.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfSource.h"
#import "LWShelfState.h"
#import "LWShortcutMap.h"

@class LWShelfPlayerView, LWShelfWindow, LWShortcutOverlay;

NS_ASSUME_NONNULL_BEGIN

/**
 Carries out the shortcuts of the shelf window, whether they come from the keyboard or from the menu bar.

 What exists stands in `LWShortcutMap`. This class only knows what each of them does and when it can.
 */
@interface LWShelfCommands : NSObject <NSMenuItemValidation, NSMenuDelegate>

/**
 Takes over the keys of a window.

 @param window The window, whose content is the shelf. It keeps the commands by its `keyFilter`.
 @param source The source of the shelf, which knows the digits.
 @return The commands.
 */
- (instancetype)initWithWindow:(LWShelfWindow *)window source:(id<LWShelfSource>)source NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// The player of the shelf.
@property (nonatomic, weak, nullable) LWShelfPlayerView *player;

/**
 Creates an item for the menu bar that opens a page.

 @param page  The page.
 @param title What stands there.
 @return The item with its key.
 */
- (NSMenuItem *)newItemForPage:(LWShelfPage)page title:(NSString *)title;

/**
 Puts the pages, the podcasts with a digit, the sections of the settings and the steps along the shelf at the end of a menu.

 @param menu The menu, which these commands keep up to date from now on.
 */
- (void)addItemsToMenu:(NSMenu *)menu;

/// Brings names and digits in the menu up to date. The menu asks for it itself before it opens.
- (void)refreshMenu;

/// Opens the settings, and the window first where it is closed.
- (void)openSettings;

/// Shows the badges whilst the command key is held.
@property (nonatomic, readonly) LWShortcutOverlay *overlay;

/// Where the next key would apply.
@property (nonatomic, readonly) LWShortcutPlace place;

/**
 Whether a shortcut has something to act on, even where that is open already.

 @param shortcut The shortcut.
 */
- (BOOL)canCarryOut:(LWShortcut *)shortcut;

@end

NS_ASSUME_NONNULL_END
