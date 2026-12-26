//
//  LWShelfWindow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Carbon/Carbon.h>
#import "LWShelfWindow.h"
#import "LWShelfHotspot.h"
#import "LWShelfLayout.h"
#import "LWShelfMotion.h"
#import "Macros.h"
#import "NSApplication+Tools.h"
#import "NSView+ShelfOrder.h"
#import "NSView+WindowDrag.h"

static const NSSize kFirstSize = {1480, 900};
static const NSSize kSmallestSize = {1080, 680};
static const CGFloat kButtonsTop = 18;
/// How far the window buttons stay away from the edges of the spine.
static const CGFloat kButtonsMargin = 12;
/// How far the pointer may wander before a click becomes a drag, in points.
static const CGFloat kClickTolerance = 3;
/// The time in which the window fades in, in seconds.
static const NSTimeInterval kOpeningTime = 0.42;

@interface LWShelfWindow ()
@property (nonatomic, getter=isKeyboardInUse) BOOL keyboardInUse;
/// The press that moves the window as soon as the pointer leaves the click tolerance.
@property (nonatomic, strong, nullable) NSEvent *press;
/// Where that press landed and everything around it, also when a view is taken away before the button comes up.
@property (nonatomic, copy, nullable) NSArray<NSView *> *pressedViews;
/// Whether the press became a drag. Until the next one nobody hears of its movements.
@property (nonatomic) BOOL isDragged;
/// Who carries a book with the press.
@property (nonatomic, copy, nullable) void (^taker)(NSEvent *_Nullable event);
@end

void LWPostAnnouncement(NSString *text, NSWindow *window) {
    NSAccessibilityPostNotificationWithUserInfo(window, NSAccessibilityAnnouncementRequestedNotification, @{
        NSAccessibilityAnnouncementKey: text, NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium)
    });
}

void LWShelfAnnounce(NSString *text, NSView *view) {
    if ([view.window conformsToProtocol:@protocol(LWSeenWindow)]) [(NSWindow<LWSeenWindow> *)view.window announce:text];
}

void LWShelfNoteAction(NSView *view) {
    let window = [view.window isKindOfClass:LWShelfWindow.class] ? (LWShelfWindow *)view.window : nil;
    if (window.listenerDidAct) window.listenerDidAct();
}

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
    self.title = NSApplication.applicationName;
    self.tabbingMode = NSWindowTabbingModeDisallowed;
    self.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    self.releasedWhenClosed = NO;
    self.contentView = shelf;
    self.initialFirstResponder = shelf;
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
    [center addObserver:self selector:@selector(losePress) name:NSWindowWillCloseNotification object:self];
    [self placeButtons];

    return self;
}

- (void)comeForward {
    if (self.isMiniaturized) {
        [self deminiaturize:nil];
        return;
    }
    let opens = !self.isVisible;
    if (opens) self.alphaValue = 0;
    [self makeKeyAndOrderFront:nil];
    if (!opens) return;

    let duration = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion ? LWShelfFadeTime : kOpeningTime;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = duration;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        self.animator.alphaValue = 1;
    }];
    // Whilst the display sleeps macOS animates nothing, and the window would stay out of sight.
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endFade) object:nil];
    [self performSelector:@selector(endFade) withObject:nil afterDelay:duration + 0.1 inModes:@[NSRunLoopCommonModes]];
}

- (void)endFade { self.alphaValue = 1; }

/// Without the focus the end of a key or a press may never arrive.
- (void)endHolding {
    if (self.modifiersDidChange) self.modifiersDidChange(nil);
    [self losePress];
    [self givePressTo:nil];
}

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

    let step = (LWShelfSpineWidthOfPage(LWShelfPageToday) - 2 * kButtonsMargin - size.width) / (buttons.count - 1);
    [buttons enumerateObjectsUsingBlock:^(NSButton *button, NSUInteger index, BOOL *stop) {
        [button setFrameOrigin:NSMakePoint(kButtonsMargin + index * step, bar.isFlipped ? kButtonsTop : height - kButtonsTop - size.height)];
    }];
}

- (BOOL)isSeen { return (self.occlusionState & NSWindowOcclusionStateVisible) != 0; }
- (BOOL)isWatched { return NSApp.isActive && self.isSeen; }

- (void)announce:(NSString *)text { LWPostAnnouncement(text, self); }

/// The focus may be somewhere before the keyboard is used for the first time.
- (void)setKeyboardInUse:(BOOL)isInUse {
    if (isInUse == _keyboardInUse) return;

    _keyboardInUse = isInUse;
    if ([self.firstResponder isKindOfClass:LWShelfHotspot.class]) [(LWShelfHotspot *)self.firstResponder showFocus];
}

- (void)sendEvent:(NSEvent *)event {
    let isPress = event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeRightMouseDown || event.type == NSEventTypeOtherMouseDown;
    if (isPress && self.mouseWasPressed) self.mouseWasPressed();
    if ((isPress || event.type == NSEventTypeKeyDown) && self.listenerDidAct) self.listenerDidAct();
    if (event.type == NSEventTypeLeftMouseDown) self.keyboardInUse = NO;
    else if (event.type == NSEventTypeKeyDown && [self movesFocus:event]) self.keyboardInUse = YES;
    else if (event.type == NSEventTypeFlagsChanged && self.modifiersDidChange) self.modifiersDidChange(event);
    if ([self usesKey:event isLeft:NO]) return;
    // A field would only look for the next view that the system knows, and stay.
    if (self.isWriting && [self tabulates:event]) return;
    if (event.type == NSEventTypeLeftMouseDown) [self notePress:event];
    if (self.taker && [self givesTaker:event]) return;
    if (event.type == NSEventTypeLeftMouseDragged && [self takesDrag:event]) return;
    if (event.type == NSEventTypeLeftMouseUp) [self forgetPress];
    [super sendEvent:event];
}

// MARK: - Moving the window

/// Everything a view lies in below the shelf, beginning with itself. Empty for the window buttons and the edges.
- (NSArray<NSView *> *)viewsAround:(NSView *)view {
    let views = [NSMutableArray<NSView *> new];
    if ([view isDescendantOf:self.contentView]) for (NSView *next = view; next != self.contentView.superview; next = next.superview) [views addObject:next];
    return views;
}

- (void)notePress:(NSEvent *)event {
    [self losePress];
    let hit = [self.contentView.superview hitTest:event.locationInWindow];
    let views = [self viewsAround:hit];
    var isKept = views.count == 0;
    for (NSView *view in views) isKept = isKept || [view keepsDragOfPress:event];
    self.press = isKept ? nil : event;
    self.pressedViews = isKept ? nil : views;
    self.isDragged = NO;
}

- (void)forgetPress {
    self.press = nil;
    self.pressedViews = nil;
}

- (void)givePressTo:(void (^)(NSEvent *))taker {
    for (NSView *view in self.pressedViews) [view pressWasTaken];
    [self forgetPress];
    self.taker = taker;
}

/// Tells whoever carries a book about the press, and whether nobody else may hear of it.
- (BOOL)givesTaker:(NSEvent *)event {
    let isEnd = event.type == NSEventTypeLeftMouseUp;
    if (!isEnd && event.type != NSEventTypeLeftMouseDragged) return NO;

    let taker = self.taker;
    if (isEnd) self.taker = nil;
    taker(event);
    return !isEnd;
}

- (void)losePress {
    let taker = self.taker;
    self.taker = nil;
    if (taker) taker(nil);
}

/// Whether a movement belongs to the window. The first one beyond the tolerance hands the window to the system.
- (BOOL)takesDrag:(NSEvent *)event {
    if (self.isDragged) return YES;

    let press = self.press;
    let start = press.locationInWindow, now = event.locationInWindow;
    if (!press || hypot(now.x - start.x, now.y - start.y) <= kClickTolerance) return NO;

    self.isDragged = YES;
    for (NSView *view in self.pressedViews) [view pressWasTaken];
    // The system may keep the end of the press for itself.
    [self forgetPress];
    if (!(self.styleMask & NSWindowStyleMaskFullScreen)) [self performWindowDragWithEvent:press];
    return YES;
}

/// Shortcuts arrive here, before the menu bar is asked and before `-sendEvent:`.
- (BOOL)performKeyEquivalent:(NSEvent *)event { return [self usesKey:event isLeft:NO] || [super performKeyEquivalent:event]; }

- (void)keyDown:(NSEvent *)event {
    if ([self usesKey:event isLeft:YES]) return;

    if (![self tabulates:event]) [super keyDown:event];
}

/// Moves the focus for the tabulator key. With ⌃, ⌥ or ⌘ the key means something else.
- (BOOL)tabulates:(NSEvent *)event {
    let others = NSEventModifierFlagControl | NSEventModifierFlagCommand | NSEventModifierFlagOption;
    if (event.type != NSEventTypeKeyDown || event.keyCode != kVK_Tab || event.modifierFlags & others) return NO;

    if (event.modifierFlags & NSEventModifierFlagShift) [self selectPreviousKeyView:nil];
    else [self selectNextKeyView:nil];
    return YES;
}

/// Whether somebody writes in a field and no input method waits for the end of a word.
- (BOOL)isWriting {
    let editor = [self.firstResponder isKindOfClass:NSTextView.class] ? (NSTextView *)self.firstResponder : nil;
    return editor.isFieldEditor && !editor.hasMarkedText;
}

- (BOOL)usesKey:(NSEvent *)event isLeft:(BOOL)isLeft { return event.type == NSEventTypeKeyDown && self.keyFilter && self.keyFilter(event, isLeft); }

- (BOOL)movesFocus:(NSEvent *)event {
    let text = event.charactersIgnoringModifiers;
    let key = text.length ? [text characterAtIndex:0] : (unichar)0;
    return event.keyCode == kVK_Tab || (key >= NSUpArrowFunctionKey && key <= NSRightArrowFunctionKey);
}

// MARK: - The order of the tabulator key

/// The view that has the focus. The editor of a field works for the field.
- (NSView *)focusedView {
    let owner = self.firstResponder;
    let isEditor = [owner isKindOfClass:NSText.class] && ((NSText *)owner).isFieldEditor;
    id view = isEditor ? ((NSText *)owner).delegate : owner;
    return [view isKindOfClass:NSView.class] ? view : nil;
}

/// Hands the focus to the next view that takes it, and at the end begins again.
- (void)moveFocusFrom:(NSView *)start step:(NSInteger)step {
    let views = self.contentView.shelfViewsInOrder;
    let count = (NSInteger)views.count;
    let index = start ? [views indexOfObjectIdenticalTo:start] : NSNotFound;
    let from = index != NSNotFound ? (NSInteger)index : step > 0 ? -1 : count;
    for (NSInteger i = 1; i <= count; i++) {
        let next = views[(NSUInteger)(((from + i * step) % count + count) % count)];
        if (!next.canBecomeKeyView) continue;
        [self makeFirstResponder:next];
        [next scrollRectToVisible:next.bounds];
        return;
    }
}

- (void)selectNextKeyView:(id)sender { [self moveFocusFrom:self.focusedView step:1]; }
- (void)selectPreviousKeyView:(id)sender { [self moveFocusFrom:self.focusedView step:-1]; }
/// A view with stops of its own asks for these after its last and before its first one.
- (void)selectKeyViewFollowingView:(NSView *)view { [self moveFocusFrom:view step:1]; }
- (void)selectKeyViewPrecedingView:(NSView *)view { [self moveFocusFrom:view step:-1]; }

- (void)layoutIfNeeded {
    [super layoutIfNeeded];
    [self placeButtons];
}

@end
