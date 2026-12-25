//
//  NSColor+Shelf.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "NSColor+Shelf.h"
#import "Macros.h"

/// What WCAG asks of a surface that means something, against what lies around it.
static const double kSurfaceContrast = 3;
/// One step on the way of a color towards the lettering.
static const double kLift = 0.02;

/// A color with one value for each appearance.
static NSColor *Pair(uint32_t light, uint32_t dark) {
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        let match = [appearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
        return [NSColor colorWithShelfValue:[match isEqualToString:NSAppearanceNameDarkAqua] ? dark : light];
    }];
}

@implementation NSColor (Shelf)

+ (NSColor *)shelfTextColor { return Pair(0x15181c, 0xeef1f2); }
+ (NSColor *)shelfSecondaryTextColor {
    let text = self.shelfTextColor;
    return [NSColor colorWithName:nil dynamicProvider:^NSColor *(NSAppearance *appearance) {
        let isStrong = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
        __block NSColor *color;
        [appearance performAsCurrentDrawingAppearance:^{ color = [NSColor colorWithCGColor:text.CGColor]; }];
        return [color colorWithAlphaComponent:isStrong ? 1 : 0.69];
    }];
}
+ (NSColor *)shelfPaperColor { return Pair(0xffffff, 0x15181b); }
+ (NSColor *)shelfSheetColor { return Pair(0xf8f9fa, 0x1b1f23); }
+ (NSColor *)shelfSpineColor { return Pair(0xdfe4e7, 0x2b3136); }
+ (NSColor *)shelfBackColor { return Pair(0x23282c, 0x23282c); }
+ (NSColor *)shelfRailColor { return Pair(0xc9ccce, 0xa1a3a5); }
+ (NSColor *)shelfRailLightColor { return Pair(0xeceeef, 0xbdbebf); }
+ (NSColor *)shelfRailShadowColor { return Pair(0xa3a8ab, 0x828688); }
+ (NSColor *)shelfRailHoleColor { return Pair(0x4a4f53, 0x2b2f32); }
+ (NSColor *)shelfFloorColor { return Pair(0xf1efe9, 0xc1bfba); }
+ (NSColor *)shelfFloorEdgeColor { return Pair(0xc9c6bd, 0xa19e97); }
+ (NSColor *)shelfFocusColor { return [self colorWithShelfValue:0x2b7cff]; }

+ (NSColor *)shelfBadgeColor { return [self colorWithShelfValue:0xd3231f]; }

+ (NSColor *)shelfMarkTextColor { return [self colorWithShelfValue:0x15181c]; }

+ (void)fillShelfMarkFrom:(CGFloat)left to:(CGFloat)right top:(CGFloat)top height:(CGFloat)height {
    [[self colorWithShelfValue:0xffd84d] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(left - 1, top, right - left + 2, height) xRadius:4 yRadius:4] fill];
}

+ (void)markShelfEdgeOf:(CALayer *)layer color:(NSColor *)color {
    layer.borderWidth = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast ? 1 : 0;
    layer.borderColor = color.CGColor;
}

+ (NSColor *)colorWithShelfLight:(uint32_t)light dark:(uint32_t)dark { return Pair(light, dark); }

+ (NSColor *)colorWithShelfValue:(uint32_t)value {
    return [NSColor colorWithSRGBRed:((value >> 16) & 255) / 255.0
                               green:((value >> 8) & 255) / 255.0
                                blue:(value & 255) / 255.0
                               alpha:1];
}

/// The brightness as WCAG defines it, from 0 to 1.
- (double)shelfLuminance {
    let color = [self colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    double (^linear)(double) = ^(double part) { return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4); };
    return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent);
}

- (double)shelfContrastTo:(NSColor *)other {
    let one = self.shelfLuminance, two = other.shelfLuminance;
    return (MAX(one, two) + 0.05) / (MIN(one, two) + 0.05);
}

- (NSColor *)shelfColorStandingOutFrom:(NSColor *)ground {
    if ([self shelfContrastTo:ground] >= kSurfaceContrast) return self;

    let color = [self colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    let text = [NSColor.shelfTextColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    for (double part = kLift; part < 1; part += kLift) {
        let lifted = [color blendedColorWithFraction:part ofColor:text];
        if ([lifted shelfContrastTo:ground] >= kSurfaceContrast) return lifted;
    }
    return text;
}

@end
