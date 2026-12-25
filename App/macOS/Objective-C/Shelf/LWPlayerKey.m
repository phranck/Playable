//
//  LWPlayerKey.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerKey.h"
#import "Macros.h"

static const CGFloat kRadius = 10;
/// The room for the shadow around the key.
static const CGFloat kMargin = 1.5;
/// How much of its lettering the key takes on below the pointer.
static const CGFloat kLit = 0.08;

@implementation LWPlayerKey

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    // The frame of the keyboard follows the layer.
    self.layer.cornerRadius = kRadius + kMargin;
}

- (NSBezierPath *)shapeIn:(NSRect)rect { return [NSBezierPath bezierPathWithRoundedRect:rect xRadius:kRadius yRadius:kRadius]; }

- (void)drawRect:(NSRect)dirtyRect {
    let key = NSInsetRect(self.bounds, kMargin, kMargin);
    let shape = [self shapeIn:key];
    let down = self.isFlipped ? 1.0 : -1.0;
    let ink = self.letteringColor ?: NSColor.labelColor;
    if (!self.isPressed) [self drawShadowOf:key down:down];

    [self.fillColor setFill];
    [shape fill];
    [[ink colorWithAlphaComponent:self.isLit ? kLit : 0] setFill];
    [shape fill];

    let light = [NSColor colorWithWhite:1 alpha:self.isPressed ? 0 : 0.1], shade = [NSColor colorWithWhite:0 alpha:self.isPressed ? 0.2 : 0.1];
    let first = self.isPressed ? shade : light, last = self.isPressed ? light : shade;
    [[[NSGradient alloc] initWithStartingColor:first endingColor:last] drawInBezierPath:shape angle:90 * down];
    [self drawEdgeOf:key shiftedBy:down color:[NSColor colorWithWhite:self.isPressed ? 0 : 1 alpha:0.3]];
    [self drawEdgeOf:key shiftedBy:-down color:[NSColor colorWithWhite:self.isPressed ? 1 : 0 alpha:0.2]];

    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast) {
        [ink setStroke];
        [[self shapeIn:NSInsetRect(key, 0.5, 0.5)] stroke];
    }
    if (self.icon) [self drawIconAround:NSMakePoint(NSMidX(key), NSMidY(key)) color:ink];
}

/// The shadow lies only beside the key, because the key itself lets the ground through. It is drawn by hand, because
/// the direction of an `NSShadow` depends on whether the view draws into its layer or into a picture.
- (void)drawShadowOf:(NSRect)key down:(CGFloat)down {
    [NSGraphicsContext saveGraphicsState];
    let outside = [NSBezierPath bezierPathWithRect:self.bounds];
    [outside appendBezierPath:[self shapeIn:key]];
    outside.windingRule = NSWindingRuleEvenOdd;
    [outside addClip];
    [[NSColor colorWithWhite:0 alpha:0.2] setFill];
    for (NSNumber *step in @[@0.5, @1, @1.5]) [[self shapeIn:NSOffsetRect(key, step.doubleValue / 2, step.doubleValue * down)] fill];
    [NSGraphicsContext restoreGraphicsState];
}

/// The line of the key that is left when the same shape is moved by a point.
- (void)drawEdgeOf:(NSRect)key shiftedBy:(CGFloat)step color:(NSColor *)color {
    [NSGraphicsContext saveGraphicsState];
    [[self shapeIn:key] addClip];
    let edge = [NSBezierPath bezierPathWithRect:NSInsetRect(key, -2, -2)];
    [edge appendBezierPath:[self shapeIn:NSOffsetRect(key, 0, step)]];
    edge.windingRule = NSWindingRuleEvenOdd;
    [color setFill];
    [edge fill];
    [NSGraphicsContext restoreGraphicsState];
}

@end
