//
//  LWLevelControl.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWLevelControl.h"
#import "LWAppLanguage.h"
#import "LWShelfDevice.h"
#import "LWShelfLettering.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSView+WindowDrag.h"
#import <QuartzCore/QuartzCore.h>

const CGFloat LWLevelHeight = 52;

static const CGFloat kRadius = 16, kPadding = 18, kGap = 12;
static const CGFloat kEmptyStrength = 0.06;
static const double kStep = 0.05;
/// The time in which the filling glides to another level, in seconds.
static const NSTimeInterval kGlide = 0.42;
/// What WCAG asks of lettering.
static const double kLetteringContrast = 4.5;

@interface LWLevelControl ()
/// How far the filling reaches right now, on its way to `level`.
@property (nonatomic) double shownLevel;
@end

@implementation LWLevelControl {
    NSString *_name;
    BOOL _isDragged;
}

+ (id)defaultAnimationForKey:(NSAnimatablePropertyKey)key {
    return [key isEqualToString:@"shownLevel"] ? CABasicAnimation.animation : [super defaultAnimationForKey:key];
}

- (instancetype)initWithName:(NSString *)name {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, 0, LWLevelHeight)])) return nil;

    _name = [name copy];
    _fillColor = NSColor.shelfTextColor;
    _letteringColor = NSColor.shelfPaperColor;
    self.layer.cornerRadius = kRadius;
    self.accessibilityRole = NSAccessibilitySliderRole;
    self.accessibilityLabel = name;
    self.accessibilityOrientation = NSAccessibilityOrientationHorizontal;
    self.accessibilityMinValue = @0;
    self.accessibilityMaxValue = @100;
    return self;
}

- (NSSize)intrinsicContentSize { return NSMakeSize(NSViewNoIntrinsicMetric, LWLevelHeight); }

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    self.layer.cornerRadius = kRadius;
}

- (void)setProduct:(NSString *)product {
    if (product == _product || [product isEqualToString:_product]) return;
    _product = [product copy];
    self.accessibilityLabel = product ? [NSString stringWithFormat:@"%@, %@", _name, product] : _name;
    self.needsDisplay = YES;
}

- (void)setImage:(NSImage *)image { _image = image; self.needsDisplay = YES; }
- (void)setFillColor:(NSColor *)color { _fillColor = color; [self redraw]; }
- (void)setLetteringColor:(NSColor *)color { _letteringColor = color; [self redraw]; }

// MARK: - Level

- (NSInteger)percent { return lround(self.level * 100); }

- (void)setLevel:(double)level { [self setLevel:level animated:NO]; }

- (void)setShownLevel:(double)level {
    _shownLevel = level;
    self.needsDisplay = YES;
}

- (void)setLevel:(double)level animated:(BOOL)animated {
    // A comparison with NaN is false, so it ends at zero.
    let inside = level > 0 ? MIN(1, level) : 0;
    if (inside == _level) return;

    let isUnderWay = self.shownLevel != _level;
    _level = inside;
    let glides = animated && self.window && !self.prefersNoMotion;
    // Without a duration it ends a glide under way.
    if (glides || isUnderWay) [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = glides ? kGlide : 0;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        self.animator.shownLevel = inside;
    }];
    if (!glides) self.shownLevel = inside;
    NSAccessibilityPostNotification(self, NSAccessibilityValueChangedNotification);
}

/// A change by the listener.
- (BOOL)take:(double)level {
    if (!self.isEnabled) return NO;

    let old = self.level;
    self.level = level;
    if (self.level != old && self.change) self.change(self.level);
    return YES;
}

/// Goes to the next multiple of a step, so the numbers stay even.
- (BOOL)step:(NSInteger)direction { return [self take:(double)(lround(self.level / kStep) + direction) * kStep]; }

// MARK: - Pointer

- (void)takeEvent:(NSEvent *)event {
    let x = [self convertPoint:event.locationInWindow fromView:nil].x;
    if (NSWidth(self.bounds) > 0) [self take:(double)lround(x / NSWidth(self.bounds) * 100) / 100];
}

- (BOOL)keepsDragOfPress:(NSEvent *)press { return self.isEnabled; }

- (void)mouseDown:(NSEvent *)event {
    if (!self.isEnabled) return;

    _isDragged = YES;
    [self takeEvent:event];
}

- (void)mouseDragged:(NSEvent *)event { if (_isDragged) [self takeEvent:event]; }
- (void)mouseUp:(NSEvent *)event { _isDragged = NO; }

// MARK: - Keyboard and VoiceOver

- (void)keyDown:(NSEvent *)event {
    let step = [LWShelfControl stepOfEvent:event];
    if (step) [self step:step];
    else [super keyDown:event];
}

- (BOOL)accessibilityPerformPress { return NO; }
- (BOOL)accessibilityPerformIncrement { return [self step:1]; }
- (BOOL)accessibilityPerformDecrement { return [self step:-1]; }
- (id)accessibilityValue { return @(self.percent); }
- (NSString *)accessibilityValueDescription {
    return [LWAppLanguage textOfNumber:@(self.percent / 100.0) style:NSNumberFormatterPercentStyle];
}

- (void)setAccessibilityValue:(id)value { if ([value isKindOfClass:NSNumber.class]) [self take:[value doubleValue] / 100]; }

// MARK: - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    let bounds = self.bounds;
    let middle = NSMidY(bounds);
    let number = [[LWShelfLettering alloc] initWithText:@(self.percent).stringValue
                                                   font:[NSFont monospacedDigitSystemFontOfSize:15 weight:NSFontWeightRegular] limit:CGFLOAT_MAX];
    let room = NSMakeRect(kPadding, 0, NSWidth(bounds) - 2 * kPadding - number.width - kGap, NSHeight(bounds));
    void (^write)(NSColor *) = ^(NSColor *color) {
        LWShelfDrawDevice(self->_name, self.product, self.image, room, color);
        [number drawAtLeft:NSWidth(bounds) - kPadding - number.width middle:middle color:color];
    };

    [[NSBezierPath bezierPathWithRoundedRect:bounds xRadius:kRadius yRadius:kRadius] addClip];
    [[NSColor.shelfTextColor colorWithAlphaComponent:kEmptyStrength] setFill];
    NSRectFillUsingOperation(bounds, NSCompositingOperationSourceOver);
    write(NSColor.shelfTextColor);

    // Where the filling reaches into the lettering, the letters change their color with it.
    let filled = [self backingAlignedRect:NSMakeRect(0, 0, NSWidth(bounds) * self.shownLevel, NSHeight(bounds)) options:NSAlignAllEdgesNearest];
    [NSBezierPath clipRect:filled];
    let fill = [self.fillColor shelfColorStandingOutFrom:NSColor.shelfSheetColor];
    [fill setFill];
    NSRectFillUsingOperation(filled, NSCompositingOperationSourceOver);
    // The lettering belongs to the color as it was given. Another shade may need the other one.
    let paper = NSColor.shelfPaperColor, text = NSColor.shelfTextColor;
    let other = [paper shelfContrastTo:fill] > [text shelfContrastTo:fill] ? paper : text;
    write([self.letteringColor shelfContrastTo:fill] >= kLetteringContrast ? self.letteringColor : other);
}

@end
