//
//  LWSettingsPreview.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsPreview.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const NSSize kSize = {70, 42};
static const CGFloat kRadius = 6;
static const NSUInteger kCovers = 3;
/// The books of an order: where the first one stands, how large each is, and how far one of them is lifted.
static const NSRect kFirstBook = {{11, 6}, {7, 26}};
static const CGFloat kBookStep = 8, kBookLift = 5;
static const NSUInteger kLiftedBook = 3;

static NSColor *LWGray(CGFloat white) { return [NSColor colorWithWhite:white alpha:1]; }

static void LWFill(NSRect rect, CGFloat radius, NSColor *color) {
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
}

static BOOL LWIsDark(void) {
    let names = @[NSAppearanceNameAqua, NSAppearanceNameDarkAqua];
    return [[NSAppearance.currentDrawingAppearance bestMatchFromAppearancesWithNames:names] isEqualToString:NSAppearanceNameDarkAqua];
}

/// Draws a desktop with a window on it and answers with the place of the window.
static NSRect LWDrawWindow(NSRect rect, BOOL isDark) {
    LWFill(rect, kRadius, LWGray(isDark ? 0.16 : 0.90));
    let window = NSOffsetRect(NSInsetRect(rect, NSWidth(rect) * 0.18, NSHeight(rect) * 0.22), 0, -NSHeight(rect) * 0.06);
    LWFill(window, kRadius / 2, LWGray(isDark ? 0.26 : 1));
    LWFill(NSMakeRect(NSMinX(window) + 3, NSMaxY(window) - 6, NSWidth(window) - 6, 3), 1.5, LWGray(isDark ? 0.36 : 0.80));
    return window;
}

static void LWDrawHalf(NSRect rect, NSRect half, BOOL isDark) {
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(half);
    LWDrawWindow(rect, isDark);
    [NSGraphicsContext restoreGraphicsState];
}

@implementation LWSettingsPreview

/// Keeps no copy, because the appearance changes whilst it is shown.
+ (NSImage *)pictureDrawnBy:(void (^)(NSRect rect))draw {
    let picture = [NSImage imageWithSize:kSize flipped:NO drawingHandler:^BOOL(NSRect rect) {
        draw(rect);
        // A dark picture on a dark card would have no edge.
        [[NSColor colorWithWhite:0.5 alpha:0.35] setStroke];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, 0.5, 0.5) xRadius:kRadius - 0.5 yRadius:kRadius - 0.5] stroke];
        return YES;
    }];
    picture.cacheMode = NSImageCacheNever;
    return picture;
}

+ (NSImage *)pictureOfLook:(LWApplicationAppearance)look {
    return [self pictureDrawnBy:^(NSRect rect) {
        if (look != LWApplicationAppearanceAuto) {
            LWDrawWindow(rect, look == LWApplicationAppearanceDark);
            return;
        }
        NSRect left, right;
        NSDivideRect(rect, &left, &right, NSWidth(rect) / 2, NSRectEdgeMinX);
        LWDrawHalf(rect, left, NO);
        LWDrawHalf(rect, right, YES);
    }];
}

+ (NSImage *)pictureOfBackgroundInGray:(BOOL)isGray {
    return [self pictureDrawnBy:^(NSRect rect) {
        let window = LWDrawWindow(rect, LWIsDark());
        let colors = @[NSColor.systemRedColor, NSColor.systemTealColor, NSColor.systemYellowColor];
        let edge = NSHeight(window) * 0.36, step = edge * 1.3;
        let left = NSMidX(window) - (edge + (kCovers - 1) * step) / 2, bottom = NSMinY(window) + (NSHeight(window) - 6 - edge) / 2;
        for (NSUInteger index = 0; index < kCovers; index++) {
            NSColor *color = colors[index];
            if (isGray) color = [color colorUsingColorSpace:NSColorSpace.genericGrayColorSpace] ?: color;
            LWFill(NSMakeRect(left + index * step, bottom, edge, edge), 2, color);
        }
    }];
}

+ (NSImage *)pictureOfOrder:(LWShelfOrderKind)kind {
    NSArray<NSNumber *> *hues = kind == LWShelfOrderKindColor ? @[@0, @0.1, @0.17, @0.35, @0.6, @0.8]
        : kind == LWShelfOrderKindOwn ? @[@0.35, @0.6, @0.05, @0.5, @0.8, @0.15] : @[@0.6, @0.05, @0.35, @0.8, @0.15, @0.5];
    return [self pictureDrawnBy:^(NSRect rect) {
        LWFill(rect, kRadius, NSColor.shelfBackColor);
        for (NSUInteger index = 0; index < hues.count; index++) {
            let isLifted = kind == LWShelfOrderKindOwn && index == kLiftedBook;
            LWFill(NSOffsetRect(kFirstBook, kBookStep * index, isLifted ? kBookLift : 0), 0,
                   [NSColor colorWithHue:hues[index].doubleValue saturation:0.6 brightness:0.8 alpha:1]);
        }
    }];
}

@end
