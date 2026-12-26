//
//  LWShelfHotspot.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"
#import "LWShelfWindow.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSView+WindowDrag.h"

/// The thickness of the blue frame around what the keyboard would press, in points.
static const CGFloat kFocusFrame = 3;
/// How long a button is held until that means more than a click, in seconds.
static const NSTimeInterval kHoldTime = 0.3;

@interface LWShelfHotspot ()
@property (nonatomic, getter=isOver) BOOL over;
@property (nonatomic) BOOL isDown;
@end

@implementation LWShelfHotspot

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityButtonRole;
    self.focusRingType = NSFocusRingTypeNone;
    self.wantsLayer = YES;
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                       options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                                                         owner:self
                                                      userInfo:nil]];
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }

- (BOOL)accessibilityPerformPress {
    if (self.action) self.action();
    return self.action != nil;
}

- (NSMenu *)menuForEvent:(NSEvent *)event {
    return self.contextMenu ? self.contextMenu() : [super menuForEvent:event];
}

- (BOOL)accessibilityPerformShowMenu {
    let menu = self.contextMenu ? self.contextMenu() : nil;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(NSMidX(self.bounds), NSMidY(self.bounds)) inView:self];
    return menu != nil;
}

/// AppKit cuts off a part of a view that stands in a turned one.
- (NSRect)accessibilityFrame {
    if (self.superview.frameCenterRotation == 0 || !self.window) return [super accessibilityFrame];
    return [self.window convertRectToScreen:[self convertRect:self.bounds toView:nil]];
}

// MARK: - Keyboard

- (BOOL)acceptsFirstResponder { return !self.isHiddenOrHasHiddenAncestor; }

- (void)showFocus {
    let window = [self.window isKindOfClass:LWShelfWindow.class] ? (LWShelfWindow *)self.window : nil;
    self.layer.borderColor = NSColor.shelfFocusColor.CGColor;
    self.layer.borderWidth = window.isKeyboardInUse ? kFocusFrame : 0;
    if (self.frameDidChange) self.frameDidChange(window.isKeyboardInUse);
}

- (BOOL)becomeFirstResponder {
    [self showFocus];
    // A click has to end where it began, so nothing may move below it.
    if (self.didFocus && NSApp.currentEvent.type != NSEventTypeLeftMouseDown) self.didFocus();
    return [super becomeFirstResponder];
}

- (BOOL)resignFirstResponder {
    self.layer.borderWidth = 0;
    if (self.frameDidChange) self.frameDidChange(NO);
    return [super resignFirstResponder];
}

- (void)keyDown:(NSEvent *)event {
    let key = event.charactersIgnoringModifiers ?: @"";
    if (self.returnAction && [key isEqualToString:@"\r"]) self.returnAction();
    else if ([@[@" ", @"\r"] containsObject:key]) [self accessibilityPerformPress];
    else [super keyDown:event];
}

// MARK: - Pointer

- (void)pointerIsOver:(BOOL)over down:(BOOL)down {
    self.over = over;
    self.isDown = down;
    if (self.look) self.look(over, over && down);
}

- (void)refreshPointer {
    let isHere = self.window && NSApp.isActive && [self isOnTopAt:self.window.mouseLocationOutsideOfEventStream];
    [self pointerIsOver:isHere down:self.isDown];
}

- (BOOL)holds:(NSEvent *)event {
    return NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds);
}

/// Tracking areas also report what lies covered behind a front, so the window has to be asked who gets the click.
- (BOOL)isOnTopAt:(NSPoint)point {
    let content = self.window.contentView;
    return [content hitTest:[content.superview convertPoint:point fromView:nil]] == self;
}

- (void)mouseEntered:(NSEvent *)event { [self mouseMoved:event]; }

- (void)mouseMoved:(NSEvent *)event {
    let isHere = [self isOnTopAt:event.locationInWindow];
    if (isHere != self.isOver) [self pointerIsOver:isHere down:self.isDown];
}

- (void)mouseExited:(NSEvent *)event { [self pointerIsOver:NO down:self.isDown]; }

- (void)mouseDown:(NSEvent *)event {
    [self pointerIsOver:YES down:YES];
    if (self.hold) [self performSelector:@selector(wasHeld:) withObject:event afterDelay:kHoldTime inModes:@[NSRunLoopCommonModes]];
}

- (void)wasHeld:(NSEvent *)press { if (self.isDown && self.isOver && self.hold) self.hold(press); }
- (void)forgetHold { [NSObject cancelPreviousPerformRequestsWithTarget:self]; }

- (void)mouseDragged:(NSEvent *)event { if (self.isDown) [self pointerIsOver:[self holds:event] down:YES]; }

- (void)pressWasTaken {
    [self forgetHold];
    if (self.isDown) [self pointerIsOver:self.isOver down:NO];
}

- (void)mouseUp:(NSEvent *)event {
    [self forgetHold];
    let isClick = self.isDown && [self holds:event];
    [self pointerIsOver:[self holds:event] down:NO];
    if (isClick && self.action) self.action();
}

@end
