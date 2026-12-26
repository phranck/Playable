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

/// How opaque a pixel of a sign is that counts as seen.
static const uint8_t kVisible = 128;
/// The pixels of a point for the width of a button, which is the same on every display.
static const CGFloat kFineScale = 8;

/**
 Measures what is seen of an image, because the margins of a symbol differ from side to side.

 @param image The image, or `nil`.
 @param scale The pixels of a point. macOS moves the lines of a symbol to whole pixels, so each scale has its own answer.
 @return The visible part from the upper left corner in points. The whole image where nothing is seen, zero without one.
 */
static NSRect LWVisibleRect(NSImage *image, CGFloat scale) {
    let whole = NSMakeRect(0, 0, image.size.width, image.size.height);
    let columns = (NSInteger)ceil(NSWidth(whole) * scale), lines = (NSInteger)ceil(NSHeight(whole) * scale);
    if (columns < 1 || lines < 1) return whole;

    let map = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:columns pixelsHigh:lines bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                                                        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:4 * columns bitsPerPixel:32];
    map.size = NSMakeSize((CGFloat)columns / scale, (CGFloat)lines / scale);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:map];
    // The first line of the bitmap is the upper one, so the image has to end there as well.
    [image drawInRect:NSOffsetRect(whole, 0, map.size.height - NSHeight(whole))];
    [NSGraphicsContext restoreGraphicsState];

    let samples = (const uint8_t *)map.bitmapData;
    var left = columns, right = (NSInteger)-1, top = lines, bottom = (NSInteger)-1;
    for (NSInteger y = 0; y < lines; y++) for (NSInteger x = 0; x < columns; x++) {
        if (samples[4 * (y * columns + x) + 3] < kVisible) continue;
        left = MIN(left, x);
        right = MAX(right, x);
        top = MIN(top, y);
        bottom = y;
    }
    if (right < 0) return whole;
    return NSMakeRect((CGFloat)left / scale, (CGFloat)top / scale, (CGFloat)(right + 1 - left) / scale, (CGFloat)(bottom + 1 - top) / scale);
}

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
    _markedRange = NSMakeRange(0, 0);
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
- (void)setMarkedRange:(NSRange)range { _markedRange = range; [self redraw]; }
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
    return NSMakeSize(ceil(line.width + self.gap + NSWidth(LWVisibleRect(self.icon, kFineScale))) + 2 * self.padding, height);
}

// MARK: - Drawing

- (NSColor *)drawGroundWithRadius:(CGFloat)radius {
    let isFilled = self.isChosen || self.fillColor;
    let ink = self.isChosen ? NSColor.shelfPaperColor : self.fillColor && self.letteringColor ? self.letteringColor : NSColor.shelfTextColor;
    let strength = self.isPressed ? kPressed : self.isLit ? kLit : kRest;
    let ground = self.isChosen ? NSColor.shelfTextColor : self.fillColor;
    let shape = [NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius];
    if (isFilled) {
        [ground setFill];
        [shape fill];
    }
    [[ink colorWithAlphaComponent:isFilled ? strength - kRest : strength] setFill];
    [shape fill];
    return ink;
}

- (void)drawRect:(NSRect)dirtyRect {
    let bounds = self.bounds;
    let ink = [self drawGroundWithRadius:NSHeight(bounds) / 2];

    let icon = NSWidth(LWVisibleRect(self.icon, self.drawingScale));
    let padding = self.title.length ? self.padding : 0;
    // The advance of a line is a little wider than its ink, which must not cost it a letter.
    let line = [self letteringWithWeight:self.isChosen ? LWShelfStrongWeight : self.weight
                                   limit:NSWidth(bounds) - 2 * padding - icon - self.gap + 4];
    line.markedRange = self.markedRange;
    let left = (NSWidth(bounds) - icon - self.gap - line.width) / 2;
    if (self.icon) [self drawIconAround:NSMakePoint(left + icon / 2, NSMidY(bounds)) color:ink];
    if (self.title.length) [line drawAtLeft:left + icon + self.gap middle:NSMidY(bounds) color:ink];
}

/// The pixels of a point where it is drawn right now.
- (CGFloat)drawingScale { return MAX(1, fabs(CGContextGetUserSpaceToDeviceSpaceTransform(NSGraphicsContext.currentContext.CGContext).d)); }

- (void)drawIconAround:(NSPoint)middle color:(NSColor *)color {
    let scale = self.drawingScale;
    let seen = LWVisibleRect(self.icon, scale);
    // On whole pixels it looks exactly as it was measured.
    let place = NSMakeRect(round((middle.x - NSMidX(seen)) * scale) / scale, round((middle.y - NSMidY(seen)) * scale) / scale, self.icon.size.width, self.icon.size.height);
    let context = NSGraphicsContext.currentContext.CGContext;
    CGContextBeginTransparencyLayer(context, NULL);
    [self.icon drawInRect:place fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    [color setFill];
    NSRectFillUsingOperation(NSIntegralRect(place), NSCompositingOperationSourceIn);
    CGContextEndTransparencyLayer(context);
}

@end
