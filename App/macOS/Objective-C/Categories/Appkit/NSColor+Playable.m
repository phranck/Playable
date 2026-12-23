//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "NSColor+Playable.h"

// The player bar draws in one colour throughout, and these are the two weights it uses besides full
// strength: a control under the pointer, and the empty part of the volume slider.
// Half of what a chosen control carries, so a hover reads as an offer rather than as a choice.

static const CGFloat kPlayerHoverAlpha = 0.6;

// The ring around the avatar is the system green taken down: less saturated so it sits beside a
// photograph rather than shouting over it, and a little darker so it does not glow.
static const CGFloat kSignedInSaturationScale = 0.55;
static const CGFloat kSignedInBrightnessScale = 0.85;

// What white text needs to be read on a colour. The figure is WCAG's for normal text, and the badge's
// word is small enough to count as that rather than as large text.
static const CGFloat kReadableContrastRatio = 4.5;

// How far lightness comes down at a time whilst looking for that ratio. Small enough that a colour
// stops as soon as it is dark enough rather than overshooting into something else.
static const CGFloat kLightnessStep = 0.02;

// The rim in the light appearance, as a grey rather than black, which reads as a line around a badge
// rather than as a hole punched through the artwork. AppKit offers no opaque foreground colour between
// the two: everything softer than `textColor` gets there with alpha, and a rim that lets the cover
// through is not doing the one thing it is for.
static const CGFloat kBadgeOutlineLightness = 0.29;

// MARK: - Readable on white

// sRGB is stored gamma encoded, and brightness is not the same thing as how bright a colour looks, so
// each channel is taken back to linear before it is weighted. Straight out of the sRGB specification.
static CGFloat LWLinearChannel(CGFloat encoded) {
    return (encoded <= 0.03928 ? encoded / 12.92 : pow((encoded + 0.055) / 1.055, 2.4));
}

static CGFloat LWRelativeLuminance(NSColor *color) {
    let srgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];

    return (0.2126 * LWLinearChannel(srgb.redComponent)
            + 0.7152 * LWLinearChannel(srgb.greenComponent)
            + 0.0722 * LWLinearChannel(srgb.blueComponent));
}

// White is the brighter of the two by definition here, so its luminance of 1 is already in the numerator.
static CGFloat LWContrastAgainstWhite(NSColor *color) {
    return 1.05 / (LWRelativeLuminance(color) + 0.05);
}

// One of the three channels of an HSL colour, as the conversion back to RGB defines it.
static CGFloat LWChannelFromHue(CGFloat p, CGFloat q, CGFloat hue) {
    if (hue < 0.0) hue += 1.0;
    if (hue > 1.0) hue -= 1.0;

    if (hue < 1.0 / 6.0) return p + (q - p) * 6.0 * hue;
    if (hue < 1.0 / 2.0) return q;
    if (hue < 2.0 / 3.0) return p + (q - p) * ((2.0 / 3.0) - hue) * 6.0;

    return p;
}

// AppKit offers hue, saturation and brightness, which is HSB and not HSL: lowering brightness there
// darkens towards black whilst leaving saturation alone, which drains a pale colour instead of
// deepening it. Lightness is what wants lowering, so the conversion is done here.
static NSColor *LWColorWithLightnessScaled(NSColor *color, CGFloat scale) {
    let srgb = [color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    let red = srgb.redComponent, green = srgb.greenComponent, blue = srgb.blueComponent;
    let highest = MAX(red, MAX(green, blue));
    let lowest = MIN(red, MIN(green, blue));

    var lightness = (highest + lowest) / 2.0;
    var saturation = 0.0;
    var hue = 0.0;

    if (highest != lowest) {
        let span = highest - lowest;
        saturation = (lightness > 0.5 ? span / (2.0 - highest - lowest) : span / (highest + lowest));

        if (highest == red)        hue = (green - blue) / span + (green < blue ? 6.0 : 0.0);
        else if (highest == green) hue = (blue - red) / span + 2.0;
        else                       hue = (red - green) / span + 4.0;

        hue /= 6.0;
    }

    lightness *= scale;

    if (saturation == 0.0) {
        return [NSColor colorWithSRGBRed:lightness green:lightness blue:lightness alpha:srgb.alphaComponent];
    }

    let q = (lightness < 0.5 ? lightness * (1.0 + saturation) : lightness + saturation - lightness * saturation);
    let p = (2.0 * lightness) - q;

    return [NSColor colorWithSRGBRed:LWChannelFromHue(p, q, hue + 1.0 / 3.0)
                               green:LWChannelFromHue(p, q, hue)
                                blue:LWChannelFromHue(p, q, hue - 1.0 / 3.0)
                               alpha:srgb.alphaComponent];
}

@implementation NSColor (Playable)

// MARK: - Badges

+ (NSColor *)badgeOutlineColor {
    return [NSColor colorWithName:@"PlayableBadgeOutline" dynamicProvider:^NSColor *(NSAppearance *appearance) {
        let matchedName = [appearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];

        return ([matchedName isEqualToString:NSAppearanceNameDarkAqua]
                ? NSColor.whiteColor
                : [NSColor colorWithSRGBRed:kBadgeOutlineLightness green:kBadgeOutlineLightness blue:kBadgeOutlineLightness alpha:1.0]);
    }];
}

// MARK: - Readable on white

- (NSColor *)readableUnderWhiteText {
    let name = [NSString stringWithFormat:@"PlayableReadable%@", self.description];

    return [NSColor colorWithName:name dynamicProvider:^NSColor *(NSAppearance *appearance) {
        __block NSColor *readable = nil;
        [appearance performAsCurrentDrawingAppearance:^{
            readable = self;

            for (var scale = 1.0; scale > 0.0; scale -= kLightnessStep) {
                readable = LWColorWithLightnessScaled(self, scale);
                if (LWContrastAgainstWhite(readable) >= kReadableContrastRatio) {
                    break;
                }
            }
        }];

        return readable;
    }];
}

// MARK: - Title bar




// MARK: - Account status

+ (NSColor *)userLoggedInStatusColor {
    return [NSColor colorWithName:@"PlayableSignedIn" dynamicProvider:^NSColor *(NSAppearance *appearance) {
        // The system green differs between the appearances, so it is read inside the one being drawn
        // and taken down from there rather than from a fixed pair of numbers.
        __block NSColor *mutedGreen = nil;
        [appearance performAsCurrentDrawingAppearance:^{
            let systemGreen = [NSColor.systemGreenColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            mutedGreen = [NSColor colorWithHue:systemGreen.hueComponent
                                    saturation:systemGreen.saturationComponent * kSignedInSaturationScale
                                    brightness:systemGreen.brightnessComponent * kSignedInBrightnessScale
                                         alpha:systemGreen.alphaComponent];
        }];

        return mutedGreen;
    }];
}

+ (NSColor *)userLoggedOutStatusColor {
    return NSColor.tertiaryLabelColor;
}

// MARK: - Subscriptions

// Playable's own blue, not the system's. It marks a subscribed podcast, so it is a decision of the app
// rather than something to follow the platform on.
//
// One value for both appearances. The purple this replaced was lightened in the dark one because it
// disappeared into the background there, and the mark it paints sits on cover art behind a white rim
// rather than on the window, so it has never been the background it had to stand against.
+ (NSColor *)subscriptionColor {
    return [NSColor colorWithSRGBRed:(0.0 / 255.0) green:(127.0 / 255.0) blue:(207.0 / 255.0) alpha:1.0];
}

// MARK: - Channel detail

// The separator colour is meant for a hairline between two panes and disappears against the panel. The
// label colour at this weight reads as an edge without becoming a frame.
static const CGFloat kChannelDetailBorderAlpha = 0.35;

+ (NSColor *)channelDetailBorderColor {
    return [NSColor.labelColor colorWithAlphaComponent:kChannelDetailBorderAlpha];
}


// MARK: - Player

+ (NSColor *)playerForegroundColor {
    return NSColor.controlTextColor;
}

+ (NSColor *)playerForegroundHoverColor {
    return [NSColor.controlTextColor colorWithAlphaComponent:kPlayerHoverAlpha];
}

@end
