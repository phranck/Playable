//
//  LWShelfWindow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Carbon/Carbon.h>
#import "LWShelfWindow.h"
#import "LWShelfLayout.h"
#import "Macros.h"

static const NSSize kFirstSize = {1480, 900};
static const NSSize kSmallestSize = {1080, 680};
static const CGFloat kButtonsTop = 18;
/// How far the window buttons stay away from the edges of the spine.
static const CGFloat kButtonsMargin = 5;

@interface LWShelfWindow ()
@property (nonatomic, getter=isKeyboardInUse) BOOL keyboardInUse;
@end

@implementation LWShelfWindow

- (instancetype)initWithShelf:(NSView *)shelf autosaveName:(NSString *)autosave {
    self = [super initWithContentRect:(NSRect) {NSZeroPoint, kFirstSize}
                            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView | NSWindowStyleMaskClosable |
                                      NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (!self) return nil;

    self.titleVisibility = NSWindowTitleHidden;
    self.titlebarAppearsTransparent = YES;
    self.title = NSApplication.sharedApplication.mainMenu.itemArray.firstObject.title ?: @"";
    self.tabbingMode = NSWindowTabbingModeDisallowed;
    self.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    self.releasedWhenClosed = NO;
    self.contentView = shelf;
    self.initialFirstResponder = shelf;
    self.autorecalculatesKeyViewLoop = YES;
    self.contentMinSize = kSmallestSize;

    if (![self setFrameUsingName:autosave]) [self center];
    [self setFrameAutosaveName:autosave];

    let center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[NSWindowDidResizeNotification, NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification,
                                      NSWindowDidExitFullScreenNotification]) {
        [center addObserver:self selector:@selector(placeButtons) name:name object:self];
    }
    [center addObserver:self selector:@selector(endHolding) name:NSWindowDidResignKeyNotification object:self];
    [center addObserver:self selector:@selector(endHolding) name:NSApplicationDidResignActiveNotification object:nil];
    [self placeButtons];

    return self;
}

- (void)endHolding { if (self.modifiersDidChange) self.modifiersDidChange(nil); }

/// The system puts its buttons back whenever it arranges the title bar, so this runs after each of those moments.
- (void)placeButtons {
    if (self.styleMask & NSWindowStyleMaskFullScreen) return;

    let buttons = @[[self standardWindowButton:NSWindowCloseButton], [self standardWindowButton:NSWindowMiniaturizeButton],
                    [self standardWindowButton:NSWindowZoomButton]];
    NSView *bar = [buttons.firstObject superview];
    let container = bar.superview;
    let size = [buttons.firstObject frame].size;

    // The bar has to be as tall as the buttons reach, or they could not be clicked.
    let height = kButtonsTop + size.height + kButtonsTop / 2;
    container.frame = NSMakeRect(0, NSHeight(container.superview.bounds) - height, NSWidth(container.superview.bounds), height);
    bar.frame = container.bounds;

    let step = (LWShelfSpineWidth - 2 * kButtonsMargin - size.width) / (buttons.count - 1);
    [buttons enumerateObjectsUsingBlock:^(NSButton *button, NSUInteger index, BOOL *stop) {
        [button setFrameOrigin:NSMakePoint(kButtonsMargin + index * step, bar.isFlipped ? kButtonsTop : height - kButtonsTop - size.height)];
    }];
}

- (BOOL)isSeen { return (self.occlusionState & NSWindowOcclusionStateVisible) != 0; }
- (BOOL)isWatched { return NSApp.isActive && self.isSeen; }

- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeLeftMouseDown) self.keyboardInUse = NO;
    else if (event.type == NSEventTypeKeyDown && [self movesFocus:event]) self.keyboardInUse = YES;
    else if (event.type == NSEventTypeFlagsChanged && self.modifiersDidChange) self.modifiersDidChange(event);
    if ([self usesKey:event isLeft:NO]) return;
    [super sendEvent:event];
}

/// Shortcuts arrive here, before the menu bar is asked and before `-sendEvent:`.
- (BOOL)performKeyEquivalent:(NSEvent *)event { return [self usesKey:event isLeft:NO] || [super performKeyEquivalent:event]; }

- (void)keyDown:(NSEvent *)event { if (![self usesKey:event isLeft:YES]) [super keyDown:event]; }

- (BOOL)usesKey:(NSEvent *)event isLeft:(BOOL)isLeft { return event.type == NSEventTypeKeyDown && self.keyFilter && self.keyFilter(event, isLeft); }

- (BOOL)movesFocus:(NSEvent *)event {
    let text = event.charactersIgnoringModifiers;
    let key = text.length ? [text characterAtIndex:0] : (unichar)0;
    return event.keyCode == kVK_Tab || (key >= NSUpArrowFunctionKey && key <= NSRightArrowFunctionKey);
}

/// The window is always asked, whatever holds the focus, so the menu bar reaches the shelf from everywhere.
- (id)supplementalTargetForAction:(SEL)action sender:(id)sender {
    return [self.contentView supplementalTargetForAction:action sender:sender] ?: [super supplementalTargetForAction:action sender:sender];
}

- (void)layoutIfNeeded {
    [super layoutIfNeeded];
    [self placeButtons];
}

@end
