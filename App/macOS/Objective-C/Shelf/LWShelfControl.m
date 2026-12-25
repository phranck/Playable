//
//  LWShelfControl.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfControl.h"
#import "LWShelfMotion.h"
#import "Macros.h"

static const CGFloat kPale = 0.4;
/// How much of a page stays in view above and below the control the keyboard reached, in points.
static const CGFloat kViewMargin = 24;
static const NSTimeInterval kLookTime = 0.2;

@interface LWShelfControl ()
@property (nonatomic, getter=isLit) BOOL lit;
@property (nonatomic, getter=isPressed) BOOL pressed;
@end

@implementation LWShelfControl

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    _enabled = YES;
    self.layer.cornerRadius = NSHeight(frame) / 2;
    return self;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.layer.cornerRadius = size.height / 2;
    self.needsDisplay = YES;
}

- (BOOL)prefersNoMotion { return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion; }

- (void)redraw {
    if (self.window) LWShelfDissolve(self.layer, kLookTime);
    self.needsDisplay = YES;
}

// MARK: - Switched off

- (void)setEnabled:(BOOL)enabled {
    if (enabled == _enabled) return;

    _enabled = enabled;
    self.alphaValue = enabled ? 1 : kPale;
    self.accessibilityEnabled = enabled;
    if (enabled) return;

    [self pointerIsOver:NO down:NO];
    if (self.window.firstResponder == self) [self.window selectNextKeyView:nil];
}

- (BOOL)acceptsFirstResponder { return self.isEnabled && super.acceptsFirstResponder; }

/// A control further down in a page comes into view when the keyboard reaches it.
- (BOOL)becomeFirstResponder {
    [self scrollRectToVisible:NSInsetRect(self.bounds, 0, -kViewMargin)];
    return [super becomeFirstResponder];
}

- (BOOL)accessibilityPerformPress { return self.isEnabled && [super accessibilityPerformPress]; }

- (void)mouseDown:(NSEvent *)event { if (self.isEnabled) [super mouseDown:event]; }

- (void)pointerIsOver:(BOOL)over down:(BOOL)down {
    let isLit = over && self.isEnabled, isPressed = isLit && down;
    let isNew = isLit != self.isLit || isPressed != self.isPressed;
    self.lit = isLit;
    self.pressed = isPressed;
    [super pointerIsOver:over down:down];
    if (isNew) [self redraw];
}

// MARK: - Keyboard

+ (NSInteger)stepOfEvent:(NSEvent *)event {
    if (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagOption | NSEventModifierFlagControl)) return 0;

    let key = event.charactersIgnoringModifiers;
    switch (key.length ? [key characterAtIndex:0] : 0) {
        case NSRightArrowFunctionKey: case NSUpArrowFunctionKey: return 1;
        case NSLeftArrowFunctionKey: case NSDownArrowFunctionKey: return -1;
        default: return 0;
    }
}

@end
