//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWStatusMenuPanel.h"
#import "LWStatusMenuCard.h"

// What the panel keeps from the edge of the screen where the menu bar item sits too near one for it to
// hang straight down.
static const CGFloat kScreenEdgeMargin = 8.0;

@interface LWStatusMenuPanel ()
@property (nonatomic, strong) id localEventMonitor;
@property (nonatomic, strong) id globalEventMonitor;
@end

@implementation LWStatusMenuPanel

+ (instancetype)panelWithContentViewController:(NSViewController *)contentViewController {
    let panel = [[self alloc] initWithContentRect:NSMakeRect(0, 0, kLWStatusMenuWidth, kLWStatusMenuWidth)
                                        styleMask:(NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel)
                                          backing:NSBackingStoreBuffered
                                            defer:NO];

    panel.contentViewController = contentViewController;

    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;

    // Nothing is drawn to the panel's own edges, so a window shadow would be a rectangle of shadow
    // around a group of floating cards.
    panel.hasShadow = NO;

    // Above ordinary windows and under the menu itself, which is where something hanging off the menu
    // bar belongs.
    panel.level = NSPopUpMenuWindowLevel;

    // It goes with whichever desktop is on screen and never turns up in a screenshot of the window list.
    panel.collectionBehavior = (NSWindowCollectionBehaviorCanJoinAllSpaces
                                | NSWindowCollectionBehaviorFullScreenAuxiliary
                                | NSWindowCollectionBehaviorTransient);
    panel.hidesOnDeactivate = NO;
    panel.animationBehavior = NSWindowAnimationBehaviorUtilityWindow;

    return panel;
}

- (void)dealloc {
    [self stopWatchingForClicksElsewhere];
}

// MARK: - API

- (void)showBelowStatusItemButton:(NSStatusBarButton *)button {
    let content = self.contentViewController.view;
    [content layoutSubtreeIfNeeded];
    [self setContentSize:content.fittingSize];

    [self setFrameOrigin:[self originBelowStatusItemButton:button]];
    [self orderFrontRegardless];

    [self startWatchingForClicksElsewhere];
}

- (void)dismiss {
    if (!self.isVisible) {
        return;
    }

    [self stopWatchingForClicksElsewhere];
    [self orderOut:self];
}

// MARK: - Private

// Under the middle of the menu bar item, and brought back where the item sits so near the edge of the
// screen that the panel would hang off it.
- (NSPoint)originBelowStatusItemButton:(NSStatusBarButton *)button {
    let buttonFrame = [button.window convertRectToScreen:button.bounds];
    let panelSize = self.frame.size;

    var origin = NSMakePoint(NSMidX(buttonFrame) - (panelSize.width / 2),
                             NSMinY(buttonFrame) - panelSize.height - kLWStatusMenuSpacing);

    let visibleFrame = (button.window.screen ?: NSScreen.mainScreen).visibleFrame;
    let leftmost = NSMinX(visibleFrame) + kScreenEdgeMargin;
    let rightmost = NSMaxX(visibleFrame) - panelSize.width - kScreenEdgeMargin;
    origin.x = MIN(MAX(origin.x, leftmost), MAX(rightmost, leftmost));

    return origin;
}

// A click anywhere else puts the panel away, which is what a menu does. Two watchers are needed: the
// global one hears clicks in other applications, which never reach this process, and the local one
// hears clicks in Playable's own windows, which do.
- (void)startWatchingForClicksElsewhere {
    [self stopWatchingForClicksElsewhere];

    let clicks = (NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown);

    @weakify(self);
    self.globalEventMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:clicks handler:^(NSEvent *event) {
        @strongify(self);
        [self dismiss];
    }];

    self.localEventMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:clicks handler:^NSEvent *(NSEvent *event) {
        @strongify(self);
        if (event.window != self) {
            [self dismiss];
        }

        return event;
    }];
}

- (void)stopWatchingForClicksElsewhere {
    if (self.globalEventMonitor) {
        [NSEvent removeMonitor:self.globalEventMonitor];
        self.globalEventMonitor = nil;
    }

    if (self.localEventMonitor) {
        [NSEvent removeMonitor:self.localEventMonitor];
        self.localEventMonitor = nil;
    }
}

@end
