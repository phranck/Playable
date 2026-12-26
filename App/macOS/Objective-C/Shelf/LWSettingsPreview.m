//
//  LWSettingsPreview.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsPreview.h"
#import "Macros.h"

static const NSSize kSize = {70, 42};
static const CGFloat kRadius = 6;
static const NSUInteger kCovers = 3;
/// The player: its distance from the sides, its share of the height that stays free above and below, the edge around its cover and its lines.
static const CGFloat kPlayerInset = 6, kPlayerFree = 0.3, kCoverInset = 2, kLineHeight = 2;
/// How far the two lines reach. The upper one ends before the round end of the player.
static const CGFloat kUpperLine = 0.78, kLowerLine = 0.5;
/// A cover in the color of the player would not be seen on it, so it is half as bright.
static const CGFloat kCoverBrightness = 0.5;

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

+ (NSColor *)colorOfPlayerTint:(LWPlayerTintMode)mode {
    switch (mode) {
        case LWPlayerTintModeNone: return LWGray(LWIsDark() ? 0.32 : 0.55);
        case LWPlayerTintModeDynamic: return LWSampleColor();
        case LWPlayerTintModeSystem: return NSColor.controlAccentColor;
    }
}

+ (NSImage *)pictureOfPlayerTint:(LWPlayerTintMode)mode {
    return [self pictureDrawnBy:^(NSRect rect) {
        LWFill(rect, kRadius, LWGray(LWIsDark() ? 0.16 : 0.90));
        let player = NSInsetRect(rect, kPlayerInset, NSHeight(rect) * kPlayerFree);
        LWFill(player, NSHeight(player) / 2, [self colorOfPlayerTint:mode]);

        let edge = NSHeight(player) - 2 * kCoverInset;
        let cover = NSMakeRect(NSMinX(player) + kCoverInset, NSMinY(player) + kCoverInset, edge, edge);
        let color = [(mode == LWPlayerTintModeSystem ? NSColor.controlAccentColor : LWSampleColor()) colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        LWFill(cover, edge / 2, [NSColor colorWithHue:color.hueComponent saturation:color.saturationComponent
                                           brightness:color.brightnessComponent * kCoverBrightness alpha:1]);

        let left = NSMaxX(cover) + kCoverInset, room = NSMaxX(player) - left - kCoverInset;
        LWFill(NSMakeRect(left, NSMidY(player) + 1, room * kUpperLine, kLineHeight), kLineHeight / 2, NSColor.whiteColor);
        LWFill(NSMakeRect(left, NSMidY(player) - kLineHeight - 2, room * kLowerLine, kLineHeight), kLineHeight / 2, NSColor.whiteColor);
    }];
}

@end
