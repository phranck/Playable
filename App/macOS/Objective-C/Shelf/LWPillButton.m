//
//  LWPillButton.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPillButton.h"
#import "LWShelfLettering.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

const CGFloat LWPillHeight = 34, LWPillHeightLarge = 42;

/// The opacity of a pale pill at rest, below the pointer and pressed. A filled one takes on as much of its lettering as the pale one gains.
static const CGFloat kRest = 0.06, kLit = 0.11, kPressed = 0.17;

@implementation LWPillButton

- (instancetype)initWithTitle:(NSString *)title height:(CGFloat)height {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, height, height)])) return nil;

    _weight = LWShelfStrongWeight;
    _title = [title copy];
    self.accessibilityLabel = title;
    [self setFrameSize:self.intrinsicContentSize];
    return self;
}

// MARK: - Properties

- (void)setTitle:(NSString *)title {
    _title = [title copy];
    self.accessibilityLabel = title;
    [self invalidateIntrinsicContentSize];
    [self redraw];
}

- (void)setIcon:(NSImage *)icon {
    _icon = icon;
    [self invalidateIntrinsicContentSize];
    [self redraw];
}

- (void)setFillColor:(NSColor *)color { _fillColor = color; [self redraw]; }
- (void)setLetteringColor:(NSColor *)color { _letteringColor = color; [self redraw]; }
- (void)setWeight:(NSFontWeight)weight { _weight = weight; [self redraw]; }

- (void)setChosen:(BOOL)chosen {
    if (chosen == _chosen) return;

    _chosen = chosen;
    self.accessibilitySelected = chosen;
    [self redraw];
}

// MARK: - Measures

- (BOOL)isLarge { return NSHeight(self.frame) >= LWPillHeightLarge; }
- (CGFloat)padding { return self.isLarge ? 20 : 15; }
- (CGFloat)gap { return self.icon && self.title.length ? (self.isLarge ? 9 : 7) : 0; }

- (LWShelfLettering *)letteringWithWeight:(NSFontWeight)weight limit:(CGFloat)limit {
    return [[LWShelfLettering alloc] initWithText:self.title font:[NSFont systemFontOfSize:self.isLarge ? 15 : 14 weight:weight] limit:limit];
}

- (NSSize)intrinsicContentSize {
    let height = NSHeight(self.frame);
    if (!self.title.length) return NSMakeSize(height, height);

    let line = [self letteringWithWeight:LWShelfStrongWeight limit:CGFLOAT_MAX];
    return NSMakeSize(ceil(line.width + self.gap + self.icon.size.width) + 2 * self.padding, height);
}

// MARK: - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    let bounds = self.bounds;
    let isFilled = self.isChosen || self.fillColor;
    let ink = self.isChosen ? NSColor.shelfPaperColor : self.fillColor && self.letteringColor ? self.letteringColor : NSColor.shelfTextColor;
    let strength = self.isPressed ? kPressed : self.isLit ? kLit : kRest;
    let ground = self.isChosen ? NSColor.shelfTextColor : self.fillColor;
    let radius = NSHeight(bounds) / 2;
    let shape = [NSBezierPath bezierPathWithRoundedRect:bounds xRadius:radius yRadius:radius];
    if (isFilled) {
        [ground setFill];
        [shape fill];
    }
    [[ink colorWithAlphaComponent:isFilled ? strength - kRest : strength] setFill];
    [shape fill];

    let icon = self.icon ? self.icon.size : NSZeroSize;
    let padding = self.title.length ? self.padding : 0;
    // The advance of a line is a little wider than its ink, which must not cost it a letter.
    let line = [self letteringWithWeight:self.isChosen ? LWShelfStrongWeight : self.weight
                                   limit:NSWidth(bounds) - 2 * padding - icon.width - self.gap + 4];
    let left = (NSWidth(bounds) - icon.width - self.gap - line.width) / 2;
    if (self.icon) [self drawIconInRect:NSMakeRect(left, (NSHeight(bounds) - icon.height) / 2, icon.width, icon.height) color:ink];
    if (self.title.length) [line drawAtLeft:left + icon.width + self.gap middle:NSMidY(bounds) color:ink];
}

- (void)drawIconInRect:(NSRect)rect color:(NSColor *)color {
    let context = NSGraphicsContext.currentContext.CGContext;
    let place = [self backingAlignedRect:rect options:NSAlignAllEdgesNearest];
    CGContextBeginTransparencyLayer(context, NULL);
    [self.icon drawInRect:place fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    [color setFill];
    NSRectFillUsingOperation(place, NSCompositingOperationSourceIn);
    CGContextEndTransparencyLayer(context);
}

@end
