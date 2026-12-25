//
//  LWShelfLettering.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreText/CoreText.h>
#import "LWShelfLettering.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

const NSFontWeight LWShelfStrongWeight = 0.35;

@implementation LWShelfLettering {
    id _line;
    CGRect _ink;
    CGFloat _capHeight, _ascent, _descent;
}

- (instancetype)initWithText:(NSString *)text font:(NSFont *)font limit:(CGFloat)limit {
    if (!(self = [super init])) return nil;

    let attributes = @{NSFontAttributeName: font, (id)kCTForegroundColorFromContextAttributeName: @YES};
    id line = CFBridgingRelease(CTLineCreateWithAttributedString((CFAttributedStringRef)[[NSAttributedString alloc] initWithString:text attributes:attributes]));
    if (CTLineGetTypographicBounds((CTLineRef)line, NULL, NULL, NULL) > limit) {
        id dots = CFBridgingRelease(CTLineCreateWithAttributedString((CFAttributedStringRef)[[NSAttributedString alloc] initWithString:@"…" attributes:attributes]));
        line = CFBridgingRelease(CTLineCreateTruncatedLine((CTLineRef)line, limit, kCTLineTruncationEnd, (CTLineRef)dots)) ?: dots;
    }
    _line = line;
    _ink = CTLineGetBoundsWithOptions((CTLineRef)line, kCTLineBoundsUseGlyphPathBounds);
    if (CGRectIsNull(_ink)) _ink = CGRectZero;
    _capHeight = font.capHeight;
    _ascent = font.ascender;
    _descent = -font.descender;
    return self;
}

- (CGFloat)width { return _ink.size.width; }

- (void)drawAtLeft:(CGFloat)left middle:(CGFloat)middle color:(NSColor *)color {
    let context = NSGraphicsContext.currentContext.CGContext;
    let scale = MAX(1, fabs(CGContextGetUserSpaceToDeviceSpaceTransform(context).d));
    let start = left - CGRectGetMinX(_ink), base = round((middle + _capHeight / 2) * scale) / scale;
    [self drawAt:NSMakePoint(start, base) color:color];
    if (!self.markedRange.length) return;

    let from = start + CTLineGetOffsetForStringIndex((CTLineRef)_line, (CFIndex)self.markedRange.location, NULL);
    let to = start + CTLineGetOffsetForStringIndex((CTLineRef)_line, (CFIndex)NSMaxRange(self.markedRange), NULL);
    if (from >= to) return;

    // The marked letters are drawn once more, on their own ground and in their own color.
    [NSColor fillShelfMarkFrom:from to:to top:base - _ascent height:ceil(_ascent + _descent)];
    CGContextSaveGState(context);
    CGContextClipToRect(context, CGRectMake(from, base - 2 * _ascent, to - from, 4 * _ascent));
    [self drawAt:NSMakePoint(start, base) color:NSColor.shelfMarkTextColor];
    CGContextRestoreGState(context);
}

- (void)drawAt:(NSPoint)origin color:(NSColor *)color {
    let context = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(context);
    CGContextSetFillColorWithColor(context, color.CGColor);
    CGContextSetTextMatrix(context, CGAffineTransformMakeScale(1, -1));
    CGContextSetTextPosition(context, origin.x, origin.y);
    CTLineDraw((CTLineRef)_line, context);
    CGContextRestoreGState(context);
}

@end
