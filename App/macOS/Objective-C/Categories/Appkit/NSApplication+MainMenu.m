//
//  Created by Frank Gregor on 04.12.17.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "NSApplication+MainMenu.h"
#import "NSApplication+Tools.h"
#import "LWShelfCommands.h"
#import "LWShelfInterface.h"
#import "LWShelfPlayerView.h"

@implementation NSApplication (MainMenu)

- (void)populateMainMenuForShelf:(LWShelfInterface *)shelf {
    let mainMenu = [[NSMenu alloc] initWithTitle:@"MainMenu"];
    mainMenu.autoenablesItems = YES;

    [mainMenu addItem:[self _applicationSubmenuForShelf:shelf]];
    [mainMenu addItem:[self _podcastsSubmenuForShelf:shelf]];
    [mainMenu addItem:[self _editSubmenuForShelf:shelf]];
    [mainMenu addItem:[self _viewSubmenu]];
    [mainMenu addItem:LWShelfPlayerView.newMenuItem];
    [mainMenu addItem:[self _windowSubmenuForShelf:shelf]];
    [mainMenu addItem:[self _helpSubmenu]];

    NSApp.mainMenu = mainMenu;
}

// MARK: - Build Submenus

- (NSMenuItem *)_applicationSubmenuForShelf:(LWShelfInterface *)shelf {
    let applicationName = NSApplication.applicationName;

    let aboutMenuItem = [self _menuItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"About %@", @"Main Menu Item Title"), applicationName] action:@selector(openAbout:) target:shelf];
    let prefsMenuItem = [shelf.commands newItemForPage:LWShelfPageSettings title:NSLocalizedString(@"Settings…", @"Main Menu Item Title")];

    let servicesSubMenu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Services", @"Main Menu Item Title")];
    NSApp.servicesMenu = servicesSubMenu;
    let servicesMenuItem = NSMenuItem.new;
    servicesMenuItem.title = servicesSubMenu.title;
    servicesMenuItem.submenu = servicesSubMenu;

    let hideMenuItem = [self _menuItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"%@ Hide", @"Main Menu Item Title"), applicationName] action:@selector(hide:) target:NSApp];
    hideMenuItem.keyEquivalent = @"h";

    let hideOthersMenuItem = [self _menuItemWithTitle:NSLocalizedString(@"Hide Others", @"Main Menu Item Title") action:@selector(hideOtherApplications:) target:NSApp];
    hideOthersMenuItem.keyEquivalent = @"h";
    hideOthersMenuItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;

    let showAllMenuItem = [self _menuItemWithTitle:NSLocalizedString(@"Show All", @"Main Menu Item Title") action:@selector(unhideAllApplications:) target:NSApp];
    let quitMenuItem = [self _menuItemWithTitle:[NSString stringWithFormat:NSLocalizedString(@"Quit %@", @"Main Menu Item Title"), applicationName] action:@selector(terminate:) target:NSApp];
    quitMenuItem.keyEquivalent = @"q";

    // Build submenu
    let menu = NSMenu.new;
    [menu addItem:aboutMenuItem];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:prefsMenuItem];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:servicesMenuItem];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:hideMenuItem];
    [menu addItem:hideOthersMenuItem];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:showAllMenuItem];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:quitMenuItem];

    let menuItem = NSMenuItem.new;
    menuItem.submenu = menu;

    return menuItem;
}

- (NSMenuItem *)_podcastsSubmenuForShelf:(LWShelfInterface *)shelf {
    // Build submenu
    let menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Podcasts", @"The File menu")];
    [shelf.commands addItemsToMenu:menu];
    [menu addItem:NSMenuItem.separatorItem];

    let closeWindowMenuItem = [menu addItemWithTitle:NSLocalizedString(@"Close Window", @"Main Menu Item Title") action:@selector(performClose:) keyEquivalent:@"w"];
    closeWindowMenuItem.keyEquivalentModifierMask = NSEventModifierFlagCommand;

    let menuItem = NSMenuItem.new;
    menuItem.submenu = menu;

    return menuItem;
}

- (NSMenuItem *)_editSubmenuForShelf:(LWShelfInterface *)shelf {
    // Build submenu
    let menu = [[NSMenu alloc] initWithTitle:NSLocalizedString(@"Edit", @"The File menu")];
    [menu addItemWithTitle:NSLocalizedString(@"Cut", @"Main Menu Item Title") action:@selector(cut:) keyEquivalent:@"x"];
    [menu addItemWithTitle:NSLocalizedString(@"Copy", @"Main Menu Item Title") action:@selector(copy:) keyEquivalent:@"c"];
    [menu addItemWithTitle:NSLocalizedString(@"Paste", @"Main Menu Item Title") action:@selector(paste:) keyEquivalent:@"v"];

    var subMenuItem = [menu addItemWithTitle:NSLocalizedString( @"Paste and Match Style", nil ) action:@selector( pasteAsPlainText: ) keyEquivalent:@"V"];
    subMenuItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;

    [menu addItemWithTitle:NSLocalizedString(@"Delete", @"Main Menu Item Title") action:@selector(delete:) keyEquivalent:[NSString stringWithFormat:@"%C", (unichar)NSBackspaceCharacter]];
    [menu addItemWithTitle:NSLocalizedString(@"Select All", @"Main Menu Item Title") action:@selector(selectAll:) keyEquivalent:@"a"];

    [menu addItem:NSMenuItem.separatorItem];

    // -performFindPanelAction: would be the conventional action. The field editor of the search field
    // answers it first and would put Apple's find panel on screen instead.
    [menu addItem:[shelf.commands newItemForPage:LWShelfPageSearch title:NSLocalizedString(@"Find", @"Main Menu Item Title")]];

    let menuItem = NSMenuItem.new;
    menuItem.submenu = menu;

    return menuItem;
}

- (NSMenuItem *)_viewSubmenu {
    // Build submenu
    let localizedMenuString = NSLocalizedString(@"View", @"Main Menu Item Title");
    let menu = [[NSMenu alloc] initWithTitle:localizedMenuString];

    let fullScreenMenuItem = [menu addItemWithTitle:NSLocalizedString(@"Enter Full Screen", @"Main Menu Item Title") action:@selector(toggleFullScreen:) keyEquivalent:@"f"];
    fullScreenMenuItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagControl;

    let menuItem = [[NSMenuItem alloc] initWithTitle:localizedMenuString action:NULL keyEquivalent:@""];
    menuItem.submenu = menu;

    return menuItem;
}

- (NSMenuItem *)_windowSubmenuForShelf:(LWShelfInterface *)shelf {
    // Build submenu
    let localizedMenuString = NSLocalizedString(@"Window", @"Main Menu Item Title");
    let menu = [[NSMenu alloc] initWithTitle:localizedMenuString];

    [menu addItemWithTitle:NSLocalizedString(@"Minimize", @"Main Menu Item Title") action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [menu addItemWithTitle:NSLocalizedString(@"Zoom", @"Main Menu Item Title") action:@selector(performZoom:) keyEquivalent:@""];
    [menu addItem:NSMenuItem.separatorItem];

    var overviewMenuItem = [menu addItemWithTitle:NSLocalizedString(@"Podcast Overview", @"Main Menu Item Title") action:@selector(show:) keyEquivalent:@"0"];
    overviewMenuItem.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    overviewMenuItem.target = shelf;

    let menuItem = [[NSMenuItem alloc] initWithTitle:localizedMenuString action:NULL keyEquivalent:@""];
    menuItem.submenu = menu;
    NSApp.windowsMenu = menu;

    return menuItem;
}

- (NSMenuItem *)_helpSubmenu {
    // Build submenu
    let localizedMenuString = NSLocalizedString(@"Help", @"Main Menu Item Title");
    let menu = [[NSMenu alloc] initWithTitle:localizedMenuString];
    let applicationHelpMenuItem = [menu addItemWithTitle:[NSString stringWithFormat:@"%@ %@", NSApplication.applicationName, localizedMenuString]
                                                  action:@selector(showHelp:)
                                           keyEquivalent:@"?"];
    applicationHelpMenuItem.target = NSApp;
    
    let menuItem = [[NSMenuItem alloc] initWithTitle:localizedMenuString action:NULL keyEquivalent:@""];
    menuItem.submenu = menu;
    NSApp.helpMenu = menu;

    return menuItem;
}

// MARK: - Private Helper

- (NSMenuItem *)_menuItemWithTitle:(NSString *)title action:(SEL)action target:(id)target {
    let menuItem = NSMenuItem.new;
    menuItem.title = title;
    menuItem.action = action;
    menuItem.target = target;

    return menuItem;
}

@end
