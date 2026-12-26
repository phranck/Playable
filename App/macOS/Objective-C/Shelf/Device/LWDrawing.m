//
//  LWDrawing.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWDrawing.h"
@import CoreText;

NSColor *LWHex(uint32_t hex, CGFloat alpha) {
    return [NSColor colorWithSRGBRed:((hex >> 16) & 0xFF) / 255.0 green:((hex >> 8) & 0xFF) / 255.0 blue:(hex & 0xFF) / 255.0 alpha:alpha];
}

NSColor *LWMix(uint32_t first, uint32_t second, CGFloat share) {
    CGFloat channel[3];
    for (int index = 0; index < 3; index++) {
        int shift = 16 - 8 * index;
        channel[index] = (((first >> shift) & 0xFF) * (1 - share) + ((second >> shift) & 0xFF) * share) / 255.0;
    }
    return [NSColor colorWithSRGBRed:channel[0] green:channel[1] blue:channel[2] alpha:1];
}

NSColor *LWWhite(CGFloat alpha) { return LWHex(0xFFFFFF, alpha); }
NSColor *LWBlack(CGFloat alpha) { return LWHex(0x000000, alpha); }

/// The color space every image is drawn in.
static CGColorSpaceRef LWSpace(void) {
    static CGColorSpaceRef space;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB); });
    return space;
}

id LWImage(CGSize size, void (^draw)(CGContextRef)) {
    size_t width = (size_t)ceil(size.width * LWImageScale), height = (size_t)ceil(size.height * LWImageScale);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, LWSpace(), (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, LWImageScale, -LWImageScale);
    NSGraphicsContext *previous = NSGraphicsContext.currentContext;
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:YES];
    draw(context);
    NSGraphicsContext.currentContext = previous;
    id image = CFBridgingRelease(CGBitmapContextCreateImage(context));
    CGContextRelease(context);
    return image;
}

void LWDrawLayer(CALayer *layer, void (^draw)(CGContextRef)) {
    layer.contents = LWImage(layer.bounds.size, draw);
}

CALayer *LWLayer(CGRect frame) {
    CALayer *layer = [CALayer layer];
    layer.frame = frame;
    layer.contentsScale = LWImageScale;
    return layer;
}

void LWWithoutAnimation(void (^changes)(void)) {
    [CATransaction begin];
    CATransaction.disableActions = YES;
    changes();
    [CATransaction commit];
}

void LWDrawImage(CGContextRef context, CGImageRef image, CGRect rect) {
    CGContextSaveGState(context);
    CGContextTranslateCTM(context, 0, CGRectGetMaxY(rect));
    CGContextScaleCTM(context, 1, -1);
    CGContextDrawImage(context, CGRectMake(rect.origin.x, 0, rect.size.width, rect.size.height), image);
    CGContextRestoreGState(context);
}

CGPathRef LWRounded(CGRect rect, CGFloat radius) {
    CGFloat limit = MIN(radius, MIN(rect.size.width, rect.size.height) / 2);
    return (CGPathRef)CFAutorelease(CGPathCreateWithRoundedRect(rect, limit, limit, NULL));
}

CGPathRef LWCapsule(CGRect rect) { return LWRounded(rect, CGFLOAT_MAX); }

CGPathRef LWCircle(CGPoint center, CGFloat radius) {
    return (CGPathRef)CFAutorelease(CGPathCreateWithEllipseInRect(CGRectMake(center.x - radius, center.y - radius, 2 * radius, 2 * radius), NULL));
}

void LWFill(CGContextRef context, CGPathRef path, NSColor *color) {
    CGContextAddPath(context, path);
    CGContextSetFillColorWithColor(context, color.CGColor);
    CGContextFillPath(context);
}

/// A gradient of colors at locations, which the caller releases.
static CGGradientRef LWCreateGradient(NSArray<NSColor *> *colors, NSArray<NSNumber *> *stops) CF_RETURNS_RETAINED;
static CGGradientRef LWCreateGradient(NSArray<NSColor *> *colors, NSArray<NSNumber *> *stops) {
    NSMutableArray *references = [NSMutableArray array];
    CGFloat locations[24];
    for (NSUInteger index = 0; index < colors.count; index++) {
        [references addObject:(__bridge id)colors[index].CGColor];
        locations[index] = stops ? stops[index].doubleValue : (CGFloat)index / (colors.count - 1);
    }
    return CGGradientCreateWithColors(LWSpace(), (__bridge CFArrayRef)references, locations);
}

void LWGradient(CGContextRef context, CGPathRef path, NSArray<NSColor *> *colors, NSArray<NSNumber *> *stops, CGPoint from, CGPoint to) {
    CGGradientRef gradient = LWCreateGradient(colors, stops);
    CGContextSaveGState(context);
    CGContextAddPath(context, path);
    CGContextClip(context);
    CGContextDrawLinearGradient(context, gradient, from, to, kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGContextRestoreGState(context);
    CGGradientRelease(gradient);
}

void LWGradientDown(CGContextRef context, CGPathRef path, NSArray<NSColor *> *colors, NSArray<NSNumber *> *stops) {
    CGRect bounds = CGPathGetBoundingBox(path);
    LWGradient(context, path, colors, stops, bounds.origin, CGPointMake(bounds.origin.x, CGRectGetMaxY(bounds)));
}

void LWRadial(CGContextRef context, CGPathRef path, NSArray<NSColor *> *colors, NSArray<NSNumber *> *stops, CGPoint center, CGFloat radius) {
    CGGradientRef gradient = LWCreateGradient(colors, stops);
    CGContextSaveGState(context);
    CGContextAddPath(context, path);
    CGContextClip(context);
    CGContextDrawRadialGradient(context, gradient, center, 0, center, radius, 0);
    CGContextRestoreGState(context);
    CGGradientRelease(gradient);
}

/// Sets a shadow in points with y pointing down. Core Graphics takes it in pixels, y pointing up, and a blur of twice the deviation.
static void LWSetShadow(CGContextRef context, NSColor *color, CGFloat dx, CGFloat dy, CGFloat radius) {
    CGFloat scale = fabs(CGContextGetCTM(context).a);
    CGContextSetShadowWithColor(context, CGSizeMake(dx * scale, -dy * scale), 2 * radius * scale, color.CGColor);
}

/// How far a shape is moved out of the picture, so that only its shadow falls into it.
static const CGFloat LWAway = 4000;

void LWInnerShadow(CGContextRef context, CGPathRef path, NSColor *color, CGFloat dx, CGFloat dy, CGFloat radius) {
    CGContextSaveGState(context);
    CGContextAddPath(context, path);
    CGContextClip(context);
    LWSetShadow(context, color, dx + LWAway, dy, radius);
    CGContextTranslateCTM(context, -LWAway, 0);
    CGContextAddRect(context, CGRectInset(CGPathGetBoundingBox(path), -60, -60));
    CGContextAddPath(context, path);
    CGContextSetFillColorWithColor(context, NSColor.blackColor.CGColor);
    CGContextEOFillPath(context);
    CGContextRestoreGState(context);
}

void LWDropShadow(CGContextRef context, CGPathRef path, NSColor *color, CGFloat dx, CGFloat dy, CGFloat radius) {
    CGContextSaveGState(context);
    LWSetShadow(context, color, dx + LWAway, dy, radius);
    CGContextTranslateCTM(context, -LWAway, 0);
    LWFill(context, path, NSColor.blackColor);
    CGContextRestoreGState(context);
}

/// A line of text with its letter spacing.
static NSAttributedString *LWStyled(NSString *text, NSFont *font, CGFloat tracking, NSColor *color) {
    return [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: font, NSKernAttributeName: @(tracking), NSForegroundColorAttributeName: color}];
}

/// A line cut to a width with an ellipsis where it is longer.
static CTLineRef LWCreateLine(NSString *text, NSFont *font, CGFloat tracking, NSColor *color, CGFloat width) CF_RETURNS_RETAINED;
static CTLineRef LWCreateLine(NSString *text, NSFont *font, CGFloat tracking, NSColor *color, CGFloat width) {
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)LWStyled(text, font, tracking, color));
    if (width > 0 && CTLineGetTypographicBounds(line, NULL, NULL, NULL) > width) {
        CTLineRef mark = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)LWStyled(@"…", font, tracking, color));
        CTLineRef cut = CTLineCreateTruncatedLine(line, width, kCTLineTruncationEnd, mark);
        CFRelease(mark);
        if (cut) {
            CFRelease(line);
            line = cut;
        }
    }
    return line;
}

void LWText(CGContextRef context, NSString *text, NSFont *font, CGFloat tracking, NSColor *color, CGPoint baseline, LWTextAlignment alignment, CGFloat width) {
    CTLineRef line = LWCreateLine(text, font, tracking, color, width);
    CGFloat advance = CTLineGetTypographicBounds(line, NULL, NULL, NULL) - tracking;
    CGFloat x = baseline.x - (alignment == LWTextCenter ? advance / 2 : alignment == LWTextRight ? advance : 0);
    CGContextSaveGState(context);
    CGContextSetTextMatrix(context, CGAffineTransformMakeScale(1, -1));
    CGContextSetTextPosition(context, x, baseline.y);
    CTLineDraw(line, context);
    CGContextRestoreGState(context);
    CFRelease(line);
}

NSFont *LWCaptionFont(CGFloat size) {
    return [NSFont fontWithName:@"JetBrainsMono-Regular" size:size] ?: [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
}

NSFont *LWNameFont(CGFloat size) {
    return [NSFont fontWithName:@"BarlowCondensed-SemiBold" size:size] ?: [NSFont systemFontOfSize:size];
}
