//
//  LWShelfLettering.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreText/CoreText.h>
#import "LWShelfLettering.h"
#import "Macros.h"

const NSFontWeight LWShelfStrongWeight = 0.35;

@implementation LWShelfLettering {
    id _line;
    CGRect _ink;
    CGFloat _capHeight;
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
    return self;
}

- (CGFloat)width { return _ink.size.width; }

- (void)drawAtLeft:(CGFloat)left middle:(CGFloat)middle color:(NSColor *)color {
    let context = NSGraphicsContext.currentContext.CGContext;
    let scale = MAX(1, fabs(CGContextGetUserSpaceToDeviceSpaceTransform(context).d));
    CGContextSaveGState(context);
    CGContextSetFillColorWithColor(context, color.CGColor);
    CGContextSetTextMatrix(context, CGAffineTransformMakeScale(1, -1));
    CGContextSetTextPosition(context, left - CGRectGetMinX(_ink), round((middle + _capHeight / 2) * scale) / scale);
    CTLineDraw((CTLineRef)_line, context);
    CGContextRestoreGState(context);
}

@end
