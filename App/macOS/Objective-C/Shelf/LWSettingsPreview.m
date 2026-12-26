//
//  LWSettingsPreview.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsPreview.h"
#import "LWStatusMenuCard.h"
#import "LWStatusMenuPlayerRow.h"
#import "Macros.h"
#import "NSImage+Playable.h"

static const NSSize kSize = {70, 42};
static const CGFloat kRadius = 6;
static const NSUInteger kCovers = 3;
/// The player in the menu bar: how much smaller than in its panel it is, and its distance from the sides.
static const CGFloat kPlayerScale = 0.36, kPlayerInset = 4;
/// How far its bars reach, as shares of the height they have, and how firmly they are drawn.
static const CGFloat kBars[] = {0.45, 0.9, 0.65, 0.35};
static const NSUInteger kBarCount = sizeof(kBars) / sizeof(kBars[0]);
static const CGFloat kBarOpacity = 0.7;

static NSColor *LWGray(CGFloat white) { return [NSColor colorWithWhite:white alpha:1]; }

/// Stands for the color of a cover. It is far from the usual accent colors, so the choices never look alike.
static NSColor *LWSampleColor(void) { return [NSColor colorWithHue:0.93 saturation:0.55 brightness:0.62 alpha:1]; }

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

/// Keeps no copy, because the appearance and the accent color change whilst it is shown.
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

/// The color that lies on the card of the player, if any.
+ (nullable NSColor *)colorOfPlayerTint:(LWPlayerTintMode)mode {
    switch (mode) {
        case LWPlayerTintModeNone: return nil;
        case LWPlayerTintModeDynamic: return LWSampleColor();
        case LWPlayerTintModeSystem: return NSColor.controlAccentColor;
    }
}

/// Draws the card in the measures of the panel. Its cover has its own color in every mode.
+ (void)drawPlayerInCard:(NSRect)card tint:(LWPlayerTintMode)mode {
    LWFill(card, kLWStatusMenuCardCornerRadius, LWGray(LWIsDark() ? 0.26 : 1));
    let tint = [self colorOfPlayerTint:mode];
    if (tint) LWFill(card, kLWStatusMenuCardCornerRadius, [tint colorWithAlphaComponent:kLWStatusMenuPlayerWashOpacity]);

    let row = NSInsetRect(card, kLWStatusMenuListCardPadding, kLWStatusMenuListCardPadding);
    let edge = kLWStatusMenuPlayerRowHeight, button = kLWStatusMenuPlayerControlEdgeLength, gap = kLWStatusMenuPlayerRowSpacing;
    LWFill(NSMakeRect(NSMinX(row), NSMinY(row), edge, edge), kLWStatusMenuInnerCornerRadius, LWSampleColor());

    // The sample color is dark enough for white signs.
    let ink = mode == LWPlayerTintModeDynamic ? NSColor.whiteColor : NSColor.labelColor;
    var right = NSMaxX(row);
    for (NSString *name in @[@"stop.circle.fill", @"pause.circle.fill"]) {
        let sign = [NSImage hierarchicalSymbolNamed:name pointSize:button color:tint ? ink : NSColor.secondaryLabelColor description:nil];
        let mark = sign.inkBounds;
        let size = sign.size;
        [sign drawInRect:NSMakeRect(right - button / 2 - NSMidX(mark), NSMidY(row) - NSMidY(mark), size.width, size.height)];
        right -= button + gap / 2;
    }

    let left = NSMinX(row) + edge + gap, step = (right - gap / 2 - left) / kBarCount;
    let width = kLWStatusMenuPlayerBarWidth, bottom = NSMinY(row) + kLWStatusMenuPlayerBarInset;
    for (NSUInteger index = 0; index < kBarCount; index++) {
        let height = kBars[index] * (NSHeight(row) - 2 * kLWStatusMenuPlayerBarInset);
        LWFill(NSMakeRect(left + index * step + (step - width) / 2, bottom, width, height), width / 2, [ink colorWithAlphaComponent:kBarOpacity]);
    }
}

+ (NSImage *)pictureOfPlayerTint:(LWPlayerTintMode)mode {
    return [self pictureDrawnBy:^(NSRect rect) {
        LWFill(rect, kRadius, LWGray(LWIsDark() ? 0.16 : 0.90));
        let height = kLWStatusMenuPlayerRowHeight + 2 * kLWStatusMenuListCardPadding;
        [NSGraphicsContext saveGraphicsState];
        let smaller = NSAffineTransform.transform;
        [smaller translateXBy:NSMinX(rect) + kPlayerInset yBy:NSMidY(rect) - height * kPlayerScale / 2];
        [smaller scaleBy:kPlayerScale];
        [smaller concat];
        [self drawPlayerInCard:NSMakeRect(0, 0, (NSWidth(rect) - 2 * kPlayerInset) / kPlayerScale, height) tint:mode];
        [NSGraphicsContext restoreGraphicsState];
    }];
}

@end
