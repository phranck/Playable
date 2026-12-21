//
//  Created by Frank Gregor on 16.01.15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//

/*
 The MIT License (MIT)
 Copyright © 2014 Frank Gregor, <phranck@cocoanaut.com>
 http://cocoanaut.mit-license.org

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the “Software”), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.
 */

@import Carbon;
@import QuartzCore;

#import "LWPreferencesWindowController.h"

static NSString *const kToolbarIdentifier       = @"LWPreferencesToolbar";
static NSString *const kWindowFrameAutosaveName = @"LWPreferencesWindow";

// Only ever on screen between two panes of different heights, so it stays short enough not to be in
// the way of somebody clicking straight through the toolbar.
static const NSTimeInterval kPaneSwitchDuration = 0.2;


#pragma mark - LWPreferencesWindow

// Escape closes the window. There is no Cancel button to carry that key equivalent, so the window
// takes the key once nothing inside the pane has wanted it.
@interface LWPreferencesWindow : NSWindow
@end

@implementation LWPreferencesWindow

- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == kVK_Escape) {
        [self close];
        return;
    }

    [super keyDown:event];
}

@end


#pragma mark - LWPreferencesWindowController

@interface LWPreferencesWindowController () <NSToolbarDelegate>
@property (nonatomic, copy) NSArray<NSViewController<LWPreferencesWindowControllerProtocol> *> *viewControllers;
@property (nullable, nonatomic, weak) NSViewController<LWPreferencesWindowControllerProtocol> *activeViewController;
@property (nonatomic, readonly) NSArray<NSToolbarItemIdentifier> *paneIdentifiers;
@end

@implementation LWPreferencesWindowController

- (instancetype)init {
    // The size is a placeholder: the first pane replaces it before the window is ever shown.
    let window = [[LWPreferencesWindow alloc] initWithContentRect:NSMakeRect(0, 0, 480, 240)
                                                        styleMask:(NSWindowStyleMaskTitled |
                                                                   NSWindowStyleMaskClosable |
                                                                   NSWindowStyleMaskMiniaturizable)
                                                          backing:NSBackingStoreBuffered
                                                            defer:YES];
    self = [super initWithWindow:window];
    if (!self) return nil;

    _viewControllers = @[];

    window.contentView = NSView.new;
    window.releasedWhenClosed = NO;

    // The selected toolbar item already carries the pane's name, and macOS puts a visible title beside
    // the close button, where it would repeat that name a second time. The title is still set, because
    // the Window menu and VoiceOver read it.
    window.titleVisibility = NSWindowTitleHidden;

    // Saving covers the position. The size is overwritten by whichever pane opens, so only the corner
    // the window is left at survives a restart.
    window.frameAutosaveName = kWindowFrameAutosaveName;
    if (![window setFrameUsingName:kWindowFrameAutosaveName]) {
        [window center];
    }

    return self;
}

// MARK: - API

- (void)setPreferencesViewControllers:(NSArray<NSViewController<LWPreferencesWindowControllerProtocol> *> *)viewControllers {
    self.viewControllers = viewControllers;
    [self setupToolbar];

    let firstViewController = viewControllers.firstObject;
    if (firstViewController) {
        [self activateViewController:firstViewController animated:NO];
    }
}

- (void)showPreferencesWindow {
    [self showWindow:self];
    [self.window makeKeyAndOrderFront:self];
    [NSApp activate];
}

// MARK: - Setup

- (void)setupToolbar {
    let toolbar = [[NSToolbar alloc] initWithIdentifier:kToolbarIdentifier];
    toolbar.delegate = self;
    toolbar.displayMode = NSToolbarDisplayModeIconAndLabel;
    toolbar.allowsUserCustomization = NO;

    // The panes are decided in code, so a saved arrangement could only ever disagree with them.
    toolbar.autosavesConfiguration = NO;

    // NSToolbar places the whole named group in the middle by itself, which is what a preferences
    // toolbar looks like and what a pair of flexible spaces only approximates.
    toolbar.centeredItemIdentifiers = [NSSet setWithArray:self.paneIdentifiers];

    self.window.toolbar = toolbar;
}

// MARK: - Custom Accessors

- (NSArray<NSToolbarItemIdentifier> *)paneIdentifiers {
    let identifiers = NSMutableArray.new;
    for (NSViewController<LWPreferencesWindowControllerProtocol> *theViewController in self.viewControllers) {
        [identifiers addObject:theViewController.preferenceIdentifier];
    }

    return [NSArray arrayWithArray:identifiers];
}

// MARK: - Pane Switching

- (nullable NSViewController<LWPreferencesWindowControllerProtocol> *)viewControllerWithIdentifier:(NSString *)identifier {
    for (NSViewController<LWPreferencesWindowControllerProtocol> *theViewController in self.viewControllers) {
        if ([theViewController.preferenceIdentifier isEqualToString:identifier]) {
            return theViewController;
        }
    }

    return nil;
}

- (void)activateViewController:(NSViewController<LWPreferencesWindowControllerProtocol> *)viewController animated:(BOOL)animated {
    if (self.activeViewController == viewController) {
        return;
    }

    [self.activeViewController.view removeFromSuperview];
    self.activeViewController = viewController;

    self.window.title = viewController.preferenceTitle;
    self.window.toolbar.selectedItemIdentifier = viewController.preferenceIdentifier;

    let container = self.window.contentView;
    let paneView = viewController.view;
    paneView.translatesAutoresizingMaskIntoConstraints = NO;
    [container addSubview:paneView];

    [NSLayoutConstraint activateConstraints:@[
        [paneView.topAnchor constraintEqualToAnchor:container.topAnchor],
        [paneView.leftAnchor constraintEqualToAnchor:container.leftAnchor],
        [paneView.rightAnchor constraintEqualToAnchor:container.rightAnchor],
        [paneView.bottomAnchor constraintEqualToAnchor:container.bottomAnchor],
    ]];

    [self resizeWindowToFitPane:paneView animated:animated];
}

// The pane states its own size through Auto Layout and the window takes it, so a pane is never left
// squeezed into whatever the one before it happened to need. The top left corner stays where it is
// whilst the rest moves, which is where macOS anchors a window it resizes on somebody's behalf.
- (void)resizeWindowToFitPane:(NSView *)paneView animated:(BOOL)animated {
    let contentSize = paneView.fittingSize;
    let frameSize = [self.window frameRectForContentRect:NSMakeRect(0, 0, contentSize.width, contentSize.height)].size;

    let currentFrame = self.window.frame;
    let newFrame = NSMakeRect(NSMinX(currentFrame),
                              NSMaxY(currentFrame) - frameSize.height,
                              frameSize.width,
                              frameSize.height);

    if (!animated) {
        [self.window setFrame:newFrame display:YES];
        return;
    }

    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kPaneSwitchDuration;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

        [self.window.animator setFrame:newFrame display:YES];

    } completionHandler:nil];
}

// MARK: - Actions

- (void)toolbarItemAction:(NSToolbarItem *)toolbarItem {
    let viewController = [self viewControllerWithIdentifier:toolbarItem.itemIdentifier];
    if (viewController) {
        [self activateViewController:viewController animated:YES];
    }
}

// MARK: - NSToolbarDelegate

- (nullable NSToolbarItem *)toolbar:(NSToolbar *)toolbar
              itemForItemIdentifier:(NSToolbarItemIdentifier)itemIdentifier
          willBeInsertedIntoToolbar:(BOOL)flag {
    let viewController = [self viewControllerWithIdentifier:itemIdentifier];
    if (!viewController) {
        return nil;
    }

    let title = viewController.preferenceTitle;
    let toolbarItem = [[NSToolbarItem alloc] initWithItemIdentifier:itemIdentifier];
    toolbarItem.label = title;
    toolbarItem.paletteLabel = title;
    toolbarItem.image = viewController.preferenceIcon;
    toolbarItem.target = self;
    toolbarItem.action = @selector(toolbarItemAction:);

    if ([viewController respondsToSelector:@selector(preferenceToolTip)]) {
        toolbarItem.toolTip = viewController.preferenceToolTip;
    }

    return toolbarItem;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar {
    return self.paneIdentifiers;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar {
    return self.paneIdentifiers;
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarSelectableItemIdentifiers:(NSToolbar *)toolbar {
    return self.paneIdentifiers;
}

@end
